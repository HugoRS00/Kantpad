import AppKit

/// How much of the pad is ours while the key is down.
enum Hold {
    /// Edges and buttons. The middle stays the Mac's, so ⌘-clicking works as always.
    case edges
    /// Everything, including drawing in the middle.
    case full
}

enum HoldKey: String, Codable, CaseIterable {
    case anyCommand, leftCommand, rightCommand, rightOption, leftControl

    var title: String {
        switch self {
        case .anyCommand: return "⌘ (vänster eller höger)"
        case .leftCommand: return "Vänster ⌘"
        case .rightCommand: return "Höger ⌘"
        case .rightOption: return "Höger ⌥"
        case .leftControl: return "Vänster ⌃"
        }
    }

    /// macOS marks each modifier key with its own bit, which tells left from right.
    private var bits: [(UInt64, Hold)] {
        switch self {
        case .anyCommand: return [(0x08, .edges), (0x10, .full)]
        case .leftCommand: return [(0x08, .edges)]
        case .rightCommand: return [(0x10, .full)]
        case .rightOption: return [(0x40, .full)]
        case .leftControl: return [(0x01, .full)]
        }
    }
    private static let allBits: UInt64 = 0x207F

    /// Asks macOS which modifier keys are down. It needs no permission and says nothing about typing.
    var held: Hold? { hold(for: CGEventSource.flagsState(.hidSystemState).rawValue) }

    /// Only the key on its own counts. ⌘ together with ⇧ is somebody's shortcut.
    func hold(for flags: UInt64) -> Hold? {
        bits.first { $0.0 == flags & Self.allBits }?.1
    }
}

enum HudMode: String, Codable, CaseIterable {
    case indicator, pad, off
    var title: String {
        switch self {
        case .indicator: return "Bara det du använder"
        case .pad: return "Hela styrplattan"
        case .off: return "Ingenting"
        }
    }
}

struct Config: Codable, Equatable {
    var enabled = true
    var holdKey = HoldKey.anyCommand
    var hud = HudMode.indicator
    var haptics = true
    var sliders: [String: SliderAction] = [
        Edge.left.rawValue: .brightness, Edge.right.rawValue: .volume, Edge.bottom.rawValue: .scrub,
    ]
    var buttons: [PadAction] = [.builtin(.previous), .builtin(.playPause), .builtin(.next)]
    var shapes: [String: PadAction] = [
        Shape.circle.rawValue: .builtin(.missionControl),
        Shape.zed.rawValue: .builtin(.showDesktop),
        Shape.tick.rawValue: .openApp("/System/Applications/Notes.app"),
        Shape.swipeUp.rawValue: .builtin(.appWindows),
    ]

    static let maxButtons = 8

    func slider(_ edge: Edge) -> SliderAction { sliders[edge.rawValue] ?? .none }
    func action(for shape: Shape) -> PadAction { shapes[shape.rawValue] ?? .builtin(.none) }

    private static let key = "config"

    static func load(from defaults: UserDefaults = .standard) -> Config {
        guard let data = defaults.data(forKey: key),
              let config = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return config
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Config.key) }
    }
}

extension Shape {
    var title: String {
        switch self {
        case .circle: return "Cirkel"
        case .tick: return "Bock ✓"
        case .zed: return "Z"
        case .caret: return "Spets ^"
        case .swipeUp: return "Streck uppåt"
        case .swipeDown: return "Streck nedåt"
        case .swipeLeft: return "Streck åt vänster"
        case .swipeRight: return "Streck åt höger"
        }
    }
}

extension Edge {
    var title: String {
        switch self {
        case .left: return "Vänster kant"
        case .right: return "Höger kant"
        case .bottom: return "Nederkant"
        }
    }
}
