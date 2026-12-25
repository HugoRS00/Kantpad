import AppKit

enum SliderAction: String, Codable, CaseIterable {
    case volume, brightness, scrub, none

    var title: String {
        switch self {
        case .volume: return "Volym"
        case .brightness: return "Ljusstyrka"
        case .scrub: return "Spola"
        case .none: return "Av"
        }
    }
    var icon: String {
        switch self {
        case .volume: return "speaker.wave.2.fill"
        case .brightness: return "sun.max.fill"
        case .scrub: return "forward.fill"
        case .none: return "circle.slash"
        }
    }
}

/// Everything here works without any permission. An action that needs to press keys does not belong in this app.
enum Builtin: String, Codable, CaseIterable {
    case none
    case playPause, next, previous, skipForward, skipBackward, mute
    case missionControl, appWindows, showDesktop
    case screenshot, lockScreen, sleepDisplay

    static let groups: [[Builtin]] = [
        [.playPause, .next, .previous, .skipForward, .skipBackward, .mute],
        [.missionControl, .appWindows, .showDesktop],
        [.screenshot, .lockScreen, .sleepDisplay],
    ]

    var title: String { look.0 }
    var icon: String { look.1 }

    private var look: (String, String) {
        switch self {
        case .none: return ("Ingenting", "circle.slash")
        case .playPause: return ("Spela/pausa", "playpause.fill")
        case .next: return ("Nästa", "forward.end.fill")
        case .previous: return ("Föregående", "backward.end.fill")
        case .skipForward: return ("Framåt 15 s", "goforward.15")
        case .skipBackward: return ("Bakåt 15 s", "gobackward.15")
        case .mute: return ("Ljud av/på", "speaker.slash.fill")
        case .missionControl: return ("Mission Control", "rectangle.3.group")
        case .appWindows: return ("Appens fönster", "macwindow.on.rectangle")
        case .showDesktop: return ("Visa skrivbordet", "menubar.dock.rectangle")
        case .screenshot: return ("Skärmbild", "camera.viewfinder")
        case .lockScreen: return ("Lås skärmen", "lock.fill")
        case .sleepDisplay: return ("Släck skärmen", "moon.fill")
        }
    }

    func perform() {
        switch self {
        case .none: break
        case .playPause: Media.send(.togglePlayPause)
        case .next: Media.send(.next)
        case .previous: Media.send(.previous)
        case .skipForward: Media.skip(seconds: 15)
        case .skipBackward: Media.skip(seconds: -15)
        case .mute: Volume.toggleMute()
        case .missionControl: Dock.post("com.apple.expose.awake")
        case .appWindows: Dock.post("com.apple.expose.front.awake")
        case .showDesktop: Dock.post("com.apple.showdesktop.awake")
        case .screenshot: PadAction.openApp("/System/Applications/Utilities/Screenshot.app").perform()
        case .lockScreen: Session.lock()
        case .sleepDisplay:
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["displaysleepnow"]
            try? p.run()
        }
    }
}

enum PadAction: Codable, Equatable {
    case builtin(Builtin)
    case openApp(String)
    case openURL(String)

    var title: String {
        switch self {
        case .builtin(let b): return b.title
        case .openApp(let path):
            return FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
        case .openURL(let s): return URL(string: s)?.host() ?? s
        }
    }
    var icon: String {
        switch self {
        case .builtin(let b): return b.icon
        case .openApp: return "app.fill"
        case .openURL: return "link"
        }
    }

    func perform() {
        switch self {
        case .builtin(let b): b.perform()
        case .openApp(let path):
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
        case .openURL(let s):
            if let url = URL(string: s) { NSWorkspace.shared.open(url) }
        }
    }
}

/// Talks to whatever app is playing, the same way the Now Playing controls in the menu bar do.
enum Media {
    enum Command: Int32 {
        case togglePlayPause = 2, next = 4, previous = 5, skipForward = 17, skipBackward = 18
    }

    private static let sendCommand = symbol(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
        "MRMediaRemoteSendCommand", as: MRSendCommandFn.self)

    static var isAvailable: Bool { sendCommand != nil }

    static func send(_ command: Command, _ options: [String: Any] = [:]) {
        _ = sendCommand?(command.rawValue, options as CFDictionary)
    }

    static func skip(seconds: Int) {
        send(seconds > 0 ? .skipForward : .skipBackward, ["kMRMediaRemoteOptionSkipInterval": abs(seconds)])
    }
}

enum Dock {
    private static let send = symbol(
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices",
        "CoreDockSendNotification", as: CoreDockSendFn.self)

    static var isAvailable: Bool { send != nil }

    static func post(_ name: String) { send?(name as CFString, 0) }
}

enum Session {
    private static let lockNow = symbol(
        "/System/Library/PrivateFrameworks/login.framework/login",
        "SACLockScreenImmediate", as: SACLockFn.self)

    static var isAvailable: Bool { lockNow != nil }

    static func lock() { _ = lockNow?() }
}
