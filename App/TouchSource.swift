import Foundation
import IOKit
import os

/// Finds a symbol in a system library that has no public header.
func symbol<T>(_ library: String, _ name: String, as type: T.Type) -> T? {
    guard let handle = dlopen(library, RTLD_NOW), let address = dlsym(handle, name) else { return nil }
    return unsafeBitCast(address, to: type)
}

private let multitouch = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

/// What the main thread needs to know about one reading of the pad.
struct TouchFrame {
    var fingers: [PadTouch]
    /// Nil once the key is up.
    var hold: Hold?
    /// Fingers that were on the pad before the key went down.
    var resting: Set<Int32>
}

private struct Shared {
    var key = HoldKey.anyCommand
    var isActive = false
    var resting: Set<Int32> = []
    var deliver: ((TouchFrame) -> Void)?
    /// Called once, to confirm that the trackpad really reports touches.
    var firstReading: (() -> Void)?
}

/// Shared by the main thread and the touch thread.
private let shared = OSAllocatedUnfairLock(uncheckedState: Shared())

/// Runs for every reading while a finger is on the pad. Unless the hold key is down it stops right here.
private let onFrame: MTFrameCallback = { _, touches, count, _, _ in
    var fingers: [PadTouch] = []
    if let touches, count > 0 {
        for t in UnsafeBufferPointer(start: touches, count: Int(count)) where t.state == 3 || t.state == 4 {
            fingers.append(PadTouch(id: t.identifier, x: Double(t.normalized.position.x),
                                    y: Double(t.normalized.position.y), size: Double(t.size)))
        }
    }
    if !fingers.isEmpty, let first = shared.withLockUnchecked({ s in defer { s.firstReading = nil }; return s.firstReading }) {
        DispatchQueue.main.async { first() }
    }
    let ids = Set(fingers.map(\.id))
    let (frame, deliver) = shared.withLockUnchecked { s -> (TouchFrame?, ((TouchFrame) -> Void)?) in
        let hold = s.key.held
        if hold != nil { s.resting.formIntersection(ids) } else { s.resting = ids }
        guard hold != nil || s.isActive else { return (nil, nil) }
        return (TouchFrame(fingers: fingers, hold: hold, resting: s.resting), s.deliver)
    }
    if let frame { DispatchQueue.main.async { deliver?(frame) } }
    return 0
}

/// Raw finger positions from every connected trackpad, plus its haptic motor.
final class TouchSource {
    private(set) var deviceCount = 0
    private(set) var aspect = 1.625
    private var devices: [MTDeviceRef] = []
    private var list: CFArray?
    private var actuator: CFTypeRef?
    private var notifications: IONotificationPortRef?

    private let unregister = symbol(multitouch, "MTUnregisterContactFrameCallback", as: MTRegisterFn.self)
    private let stop = symbol(multitouch, "MTDeviceStop", as: MTDeviceStopFn.self)
    private let actuate = symbol(multitouch, "MTActuatorActuate", as: MTActuatorActuateFn.self)

    /// While active, readings arrive even after the key is let go, so a gesture can end properly.
    func configure(key: HoldKey, isActive: Bool) {
        shared.withLockUnchecked { $0.key = key; $0.isActive = isActive }
    }

    func start(firstReading: @escaping () -> Void = {}, _ handler: @escaping (TouchFrame) -> Void) {
        shared.withLockUnchecked { $0.firstReading = firstReading }
        shared.withLockUnchecked { $0.deliver = handler }
        restart()
        watchForDevices()
    }

    /// Trackpads get new handles after sleep and when a Magic Trackpad connects.
    func restart() {
        for d in devices {
            unregister?(d, onFrame)
            _ = stop?(d)
        }
        devices = []
        actuator = nil
        guard let createList = symbol(multitouch, "MTDeviceCreateList", as: MTDeviceCreateListFn.self),
              let register = symbol(multitouch, "MTRegisterContactFrameCallback", as: MTRegisterFn.self),
              let start = symbol(multitouch, "MTDeviceStart", as: MTDeviceStartFn.self),
              let found = createList()?.takeRetainedValue() else { return }
        list = found
        for i in 0..<CFArrayGetCount(found) {
            guard let raw = CFArrayGetValueAtIndex(found, i) else { continue }
            let device = MTDeviceRef(mutating: raw)
            register(device, onFrame)
            _ = start(device, 0)
            devices.append(device)
            if actuator == nil { openActuator(device) }
        }
        deviceCount = devices.count
        if let first = devices.first,
           let size = symbol(multitouch, "MTDeviceGetSensorSurfaceDimensions", as: MTDeviceGetSizeFn.self) {
            var w: Int32 = 0, h: Int32 = 0
            if size(first, &w, &h) == 0, w > 0, h > 0 { aspect = Double(w) / Double(h) }
        }
    }

    enum Tick: Int32 { case light = 3, firm = 6 }

    /// False when the trackpad did not take the click.
    @discardableResult
    func tick(_ strength: Tick) -> Bool {
        guard let actuator, let actuate else { return false }
        return actuate(actuator, strength.rawValue, 0, 0, 0) == 0
    }

    private func openActuator(_ device: MTDeviceRef) {
        guard let getID = symbol(multitouch, "MTDeviceGetDeviceID", as: MTDeviceGetIDFn.self),
              let create = symbol(multitouch, "MTActuatorCreateFromDeviceID", as: MTActuatorCreateFn.self),
              let open = symbol(multitouch, "MTActuatorOpen", as: MTActuatorOpenFn.self) else { return }
        var id: UInt64 = 0
        guard getID(device, &id) == 0, let made = create(id)?.takeRetainedValue(), open(made) == 0 else { return }
        actuator = made
    }

    private func watchForDevices() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifications = port
        IONotificationPortSetDispatchQueue(port, .main)
        let me = Unmanaged.passUnretained(self).toOpaque()
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let changed: IOServiceMatchingCallback = { context, iterator in
                while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
                let source = Unmanaged<TouchSource>.fromOpaque(context!).takeUnretainedValue()
                // A trackpad needs a moment before it can be opened.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { source.restart() }
            }
            IOServiceAddMatchingNotification(port, kind, IOServiceMatching("AppleMultitouchDevice"),
                                             changed, me, &iterator)
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
        }
    }
}
