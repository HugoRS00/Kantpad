import Foundation

/// Talks to the Chrome extension, which moves the video itself. That is what makes the picture follow the finger.
final class VideoLink {
    static let standardPort = "local.kantpad.app"

    struct Status: Decodable, Equatable {
        var time: Double
        var duration: Double
    }

    var onStatus: ((Status) -> Void)?
    private let name: String
    private var port: CFMessagePort?
    private var bridges: [String: CFMessagePort] = [:]

    init(port name: String = VideoLink.standardPort) { self.name = name }

    var isConnected: Bool {
        bridges = bridges.filter { CFMessagePortIsValid($0.value) }
        return !bridges.isEmpty
    }

    func start() {
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let received: CFMessagePortCallBack = { _, kind, data, info in
            if let data = data as Data?, let info {
                Unmanaged<VideoLink>.fromOpaque(info).takeUnretainedValue().received(kind, data)
            }
            return nil
        }
        guard let made = CFMessagePortCreateLocal(nil, name as CFString, received, &context, nil) else { return }
        port = made
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(nil, made, 0), .commonModes)
        // Bridges that were running before the app answer with a hello.
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(name + ".started"), object: nil, userInfo: nil, deliverImmediately: true)
    }

    func begin() { send(["type": "begin"]) }
    /// `share` of a full slide, negative for backwards.
    func move(by share: Double) { send(["type": "move", "by": share]) }
    func end() { send(["type": "end"]) }
    func skip(seconds: Int) { send(["type": "skip", "seconds": seconds]) }

    private func received(_ kind: Int32, _ data: Data) {
        switch kind {
        case 1:
            let bridge = String(decoding: data, as: UTF8.self)
            if bridge.hasPrefix(name + ".bridge."), let remote = CFMessagePortCreateRemote(nil, bridge as CFString) {
                bridges[bridge] = remote
            }
        case 2:
            if let status = try? JSONDecoder().decode(Status.self, from: data), status.duration > 0 { onStatus?(status) }
        case 3:
            bridges[String(decoding: data, as: UTF8.self)] = nil
        default:
            break
        }
    }

    private func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        for (name, bridge) in bridges
        where CFMessagePortSendRequest(bridge, 0, data as CFData, 0.05, 0, nil, nil) != kCFMessagePortSuccess {
            bridges[name] = nil
        }
    }
}
