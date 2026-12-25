import AppKit
import SwiftUI

/// Checks the parts that talk to this Mac. Every level it touches is put back.
@main
struct SystemTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        var failures = 0
        func expect(_ ok: Bool, _ what: String) { print(ok ? "ok    \(what)" : "FAIL  \(what)"); if !ok { failures += 1 } }

        if let before = Volume.level {
            let muted = Volume.isMuted
            let target = before > 0.5 ? before - 0.1 : before + 0.1
            Volume.level = target
            usleep(150_000)
            let after = Volume.level ?? -1
            Volume.level = before
            Volume.isMuted = muted
            usleep(150_000)
            expect(abs(after - target) < 0.04, "volume follows: asked \(target), got \(after)")
            expect(abs((Volume.level ?? -1) - before) < 0.02 && Volume.isMuted == muted, "volume put back to \(before), muted \(muted)")
        } else { print("skip  this sound output has no volume of its own") }

        if let before = Brightness.level {
            let target = before > 0.5 ? before - 0.1 : before + 0.1
            Brightness.level = target
            usleep(300_000)
            let after = Brightness.level ?? -1
            Brightness.level = before
            usleep(300_000)
            expect(abs(after - target) < 0.04, "brightness follows: asked \(target), got \(after)")
            expect(abs((Brightness.level ?? -1) - before) < 0.04, "brightness put back to \(before)")
        } else { print("skip  no built-in screen is on") }

        expect(Dock.isAvailable, "Mission Control call found")

        let source = TouchSource()
        source.start { (_: TouchFrame) in }
        expect(source.deviceCount > 0, "trackpad found, aspect \(source.aspect)")
        expect(source.tick(.light), "trackpad takes a light click")
        usleep(200_000)
        expect(source.tick(.firm), "trackpad takes a firm click")

        expect(Media.isAvailable, "media control found")
        expect(Session.isAvailable, "lock screen found")
        expect(FileManager.default.fileExists(atPath: "/System/Applications/Utilities/Screenshot.app"), "screenshot app found")
        expect(HoldKey.anyCommand.hold(for: 0x100008) == .edges, "left command gives the edges")
        expect(HoldKey.anyCommand.hold(for: 0x100010) == .full, "right command gives everything")
        expect(HoldKey.anyCommand.hold(for: 0x12000A) == nil, "command with shift is a shortcut")
        expect(HoldKey.rightCommand.hold(for: 0x100008) == nil, "left command does nothing when only right is chosen")
        expect(HoldKey.allCases.allSatisfy { $0.hold(for: 0x100) == nil }, "no key down means no hold")

        let defaults = UserDefaults(suiteName: "local.kantpad.tests")!
        var config = Config()
        config.buttons.append(.openURL("https://example.com"))
        config.holdKey = .rightOption
        config.save(to: defaults)
        expect(Config.load(from: defaults) == config, "settings survive a restart")
        defaults.removePersistentDomain(forName: "local.kantpad.tests")

        let missing = Set(Builtin.allCases.map(\.icon) + SliderAction.allCases.map(\.icon)
            + ["speaker.wave.1.fill", "play.rectangle.fill", "play.slash.fill", "speaker.wave.3.fill", "sun.min.fill", "backward.fill", "questionmark", "app.fill",
               "link", "rectangle.and.hand.point.up.left.filled", "rectangle.split.3x1", "scribble", "eye", "keyboard"])
            .filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        expect(missing.isEmpty, "every icon exists \(missing)")
        let listed = Set(Builtin.groups.flatMap { $0 } + [.none])
        expect(listed == Set(Builtin.allCases), "every action is in the menu")

        snapshots(to: CommandLine.arguments.dropFirst().first ?? "build/shots")
        exit(failures == 0 ? 0 : 1)
    }

    @MainActor static func snapshots(to folder: String) {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let model = HudModel()
        let config = Config()
        model.buttons = config.buttons.map { HudButton(icon: $0.icon, title: $0.title) }
        model.sliderIcons = Dictionary(uniqueKeysWithValues: Edge.allCases.map { ($0, config.slider($0).icon) })
        model.levels = [.left: 0.55, .right: 0.71]
        let circle = (0...60).map { i -> PadPoint in
            let a = Double(i) / 60 * 2 * .pi + 1.2
            return PadPoint(x: 0.81 + 0.24 * cos(a), y: 0.48 + 0.24 * sin(a))
        }
        func shot(_ name: String) {
            let r = ImageRenderer(content: HudView(model: model).background(Color(red: 0.13, green: 0.20, blue: 0.34)))
            r.scale = 1.5
            guard let cg = r.cgImage else { return }
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        model.content = .level(icon: "speaker.wave.3.fill", value: 0.71); shot("1-volume")
        model.content = .buttons(active: 1, pressed: true); shot("2-buttons")
        model.stroke = circle; model.content = .stroke; shot("3-stroke")
        model.content = .text(icon: "rectangle.3.group", "Cirkel  →  Mission Control"); model.stroke = []; shot("4-result")
        model.content = .position(time: 222, duration: 634); shot("7-position")
        model.showsPad = true; model.activeZone = .slider(.right)
        model.content = .level(icon: "speaker.wave.3.fill", value: 0.71); shot("5-pad-slider")
        model.activeZone = .middle; model.stroke = circle; model.content = .stroke; shot("6-pad-stroke")
    }
}
