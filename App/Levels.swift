import AudioToolbox
import CoreGraphics

/// Volume of whatever is playing sound right now: speakers, headphones or AirPods.
enum Volume {
    private static var device: AudioObjectID? {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// Nil when the output has no volume of its own, such as many HDMI screens.
    static var level: Double? {
        get {
            guard let device else { return nil }
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(device, &a, &settable) == noErr, settable.boolValue else { return nil }
            var value = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr else { return nil }
            return Double(value)
        }
        set {
            guard let device, let newValue else { return }
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            var value = Float32(max(0, min(1, newValue)))
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
            if value > 0, isMuted { isMuted = false }
        }
    }

    static var isMuted: Bool {
        get {
            guard let device else { return false }
            var a = address(kAudioDevicePropertyMute)
            var value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr && value != 0
        }
        set {
            guard let device else { return }
            var a = address(kAudioDevicePropertyMute)
            var value: UInt32 = newValue ? 1 : 0
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        }
    }

    static func toggleMute() { isMuted.toggle() }
}

/// Brightness of the MacBook's own screen.
enum Brightness {
    private static let library = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
    private static let get = symbol(library, "DisplayServicesGetBrightness", as: DSGetBrightnessFn.self)
    private static let set = symbol(library, "DisplayServicesSetBrightness", as: DSSetBrightnessFn.self)

    private static var builtIn: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    /// Nil with the lid closed, when only an external screen is on.
    static var level: Double? {
        get {
            var value: Float = 0
            guard let builtIn, let get, get(builtIn, &value) == 0 else { return nil }
            return Double(value)
        }
        set {
            guard let builtIn, let set, let newValue else { return }
            _ = set(builtIn, Float(max(0, min(1, newValue))))
        }
    }
}
