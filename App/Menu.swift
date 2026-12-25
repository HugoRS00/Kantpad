import AppKit
import ServiceManagement
import UniformTypeIdentifiers

private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, icon: String? = nil, on: Bool = false, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = on ? .on : .off
        if let icon { image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { run() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = Controller(config: .load())
    private var status: NSStatusItem!
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ note: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        updateIcon()

        controller.start()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.controller.touches.restart() }
            }

        for s in [SIGTERM, SIGINT] {
            signal(s, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: s, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signals.append(source)
        }
    }

    func applicationWillTerminate(_ note: Notification) {
        controller.freePointer()
    }

    private func updateIcon() {
        let image = NSImage(systemSymbolName: "rectangle.and.hand.point.up.left.filled", accessibilityDescription: "Kantpad")
        image?.isTemplate = true
        status.button?.image = image
        status.button?.appearsDisabled = !controller.config.enabled
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let config = controller.config

        let hint = NSMenuItem(title: "Håll in \(config.holdKey.title) och använd styrplattan", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        menu.addItem(ActionItem("På", on: config.enabled) { [weak self] in
            self?.controller.update { $0.enabled.toggle() }
            self?.updateIcon()
        })
        menu.addItem(.separator())

        for edge in [Edge.left, .right, .bottom] {
            let current = config.slider(edge)
            menu.addItem(submenu("\(edge.title): \(current.title)", icon: current.icon, SliderAction.allCases.map { action in
                ActionItem(action.title, icon: action.icon, on: action == current) { [weak self] in
                    self?.controller.update { $0.sliders[edge.rawValue] = action }
                }
            }))
        }

        var buttons: [NSMenuItem] = config.buttons.enumerated().map { i, action in
            actionMenu("Knapp \(i + 1): \(action.title)", current: action) { new in
                { $0.buttons[i] = new }
            }
        }
        buttons.append(.separator())
        if config.buttons.count < Config.maxButtons {
            buttons.append(ActionItem("Lägg till knapp", icon: "plus") { [weak self] in
                self?.controller.update { $0.buttons.append(.builtin(.mute)) }
            })
        }
        if !config.buttons.isEmpty {
            buttons.append(ActionItem("Ta bort sista knappen", icon: "minus") { [weak self] in
                self?.controller.update { $0.buttons.removeLast() }
            })
        }
        menu.addItem(submenu("Knappar längst upp", icon: "rectangle.split.3x1", buttons))

        menu.addItem(submenu("Former i mitten", icon: "scribble", Shape.allCases.map { shape in
            let action = config.action(for: shape)
            return actionMenu("\(shape.title): \(action.title)", current: action) { new in
                { $0.shapes[shape.rawValue] = new }
            }
        }))
        menu.addItem(.separator())

        menu.addItem(submenu("Tangent: \(config.holdKey.title)", icon: "keyboard", HoldKey.allCases.map { key in
            ActionItem(key.title, on: key == config.holdKey) { [weak self] in
                self?.controller.update { $0.holdKey = key }
            }
        }))
        menu.addItem(submenu("Visa på skärmen: \(config.hud.title)", icon: "eye", HudMode.allCases.map { mode in
            ActionItem(mode.title, on: mode == config.hud) { [weak self] in
                self?.controller.update { $0.hud = mode }
            }
        }))
        menu.addItem(ActionItem("Känn små klick i plattan", on: config.haptics) { [weak self] in
            self?.controller.update { $0.haptics.toggle() }
        })
        let atLogin = SMAppService.mainApp.status == .enabled
        menu.addItem(ActionItem("Starta när datorn startar", on: atLogin) {
            try? atLogin ? SMAppService.mainApp.unregister() : SMAppService.mainApp.register()
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Avsluta Kantpad") { NSApp.terminate(nil) })
    }

    private func submenu(_ title: String, icon: String? = nil, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if let icon { item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
        let menu = NSMenu()
        items.forEach(menu.addItem)
        item.submenu = menu
        return item
    }

    /// A menu with every action a button or a shape can have.
    private func actionMenu(_ title: String, current: PadAction,
                            _ change: @escaping (PadAction) -> (inout Config) -> Void) -> NSMenuItem {
        let set: (PadAction) -> Void = { [weak self] in self?.controller.update(change($0)) }
        var items: [NSMenuItem] = []
        for group in Builtin.groups {
            items += group.map { b in ActionItem(b.title, icon: b.icon, on: current == .builtin(b)) { set(.builtin(b)) } }
            items.append(.separator())
        }
        var isApp = false, isURL = false
        if case .openApp = current { isApp = true }
        if case .openURL = current { isURL = true }
        items.append(ActionItem("Öppna app…", icon: "app.fill", on: isApp) { Self.askForApp().map { set(.openApp($0)) } })
        items.append(ActionItem("Öppna länk…", icon: "link", on: isURL) { Self.askForLink().map { set(.openURL($0)) } })
        items.append(.separator())
        items.append(ActionItem(Builtin.none.title, icon: Builtin.none.icon, on: current == .builtin(.none)) { set(.builtin(.none)) })
        return submenu(title, icon: current.icon, items)
    }

    private static func askForApp() -> String? {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Välj"
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private static func askForLink() -> String? {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Vilken länk ska öppnas?"
        alert.addButton(withTitle: "Spara")
        alert.addButton(withTitle: "Avbryt")
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "https://"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let full = text.contains(":") ? text : "https://\(text)"
        return URL(string: full) == nil ? nil : full
    }
}
