import Foundation

// Chrome starts this small program and talks to it over stdin and stdout.
// It hands every message on to Kantpad, and the other way around. It understands none of them.

let appPort = ProcessInfo.processInfo.environment["KANTPAD_PORT"] ?? "local.kantpad.app"
let myPort = "\(appPort).bridge.\(getpid())"

func sendToApp(_ kind: Int32, _ data: Data) {
    guard let app = CFMessagePortCreateRemote(nil, appPort as CFString) else { return }
    CFMessagePortSendRequest(app, kind, data as CFData, 0.2, 0, nil, nil)
    CFMessagePortInvalidate(app)
}

func hello() { sendToApp(1, Data(myPort.utf8)) }

let fromApp: CFMessagePortCallBack = { _, _, data, _ in
    guard let data = data as Data? else { return nil }
    var size = UInt32(data.count)
    FileHandle.standardOutput.write(Data(bytes: &size, count: 4) + data)
    return nil
}

guard let port = CFMessagePortCreateLocal(nil, myPort as CFString, fromApp, nil, nil) else { exit(1) }
CFRunLoopAddSource(CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(nil, port, 0), .commonModes)
DistributedNotificationCenter.default().addObserver(
    forName: Notification.Name(appPort + ".started"), object: nil, queue: .main) { _ in hello() }

Thread.detachNewThread {
    let input = FileHandle.standardInput
    while let head = try? input.read(upToCount: 4), head.count == 4 {
        let size = head.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
        guard size < 1 << 16, let body = try? input.read(upToCount: size), body.count == size else { break }
        DispatchQueue.main.async { sendToApp(2, body) }
    }
    // Chrome closed the extension.
    DispatchQueue.main.async { sendToApp(3, Data(myPort.utf8)); exit(0) }
}
hello()
CFRunLoopRun()
