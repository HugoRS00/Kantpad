import AppKit

/// Connects the hold key, the touches, the actions and the picture on screen.
/// It never reads what is typed and never presses a key, which is why it needs no permission.
final class Controller {
    private(set) var config: Config
    let touches = TouchSource()
    let hud = HudPanel()
    private let video = VideoLink()
    private let engine = PadEngine()
    private lazy var shield = Shield { [weak self] in self?.pressed() }

    private var watch: Timer?
    /// The key was used for a normal shortcut, so the pad waits until it has been let go.
    private var isSpent = false
    private var keyPresses: UInt32 = 0
    private var clicks: UInt32 = 0
    private var misses = 0

    /// The pointer stands still while a finger works the pad.
    private var isFrozen = false
    private var anchor = CGPoint.zero
    private var worstDrift = 0.0

    private var level: Double?
    private var steps = 0
    private var stepRemainder = 0.0
    private var lastNotch = 0
    /// What the bottom edge is moving right now, decided when the finger starts to slide.
    private enum Scrub { case idle, video(answered: Bool), steps }
    private var scrub = Scrub.idle
    private var lastMove = 0.0
    private var videoAtEnd = false

    private static var now: Double { ProcessInfo.processInfo.systemUptime }
    private static let logs = UserDefaults.standard.bool(forKey: "debugLog")

    init(config: Config) {
        self.config = config
        applyConfig()
    }

    func update(_ change: (inout Config) -> Void) {
        change(&config)
        config.save()
        stop(engine.abort())
        applyConfig()
    }

    private func applyConfig() {
        engine.geometry.buttonCount = config.buttons.count
        engine.geometry.enabledEdges = Set(Edge.allCases.filter { config.slider($0) != .none })
        engine.geometry.aspect = touches.aspect
        touches.configure(key: config.holdKey, isActive: false)
        let m = hud.model
        m.geometry = engine.geometry
        m.buttons = config.buttons.map { HudButton(icon: $0.icon, title: $0.title) }
        m.sliderIcons = Dictionary(uniqueKeysWithValues: Edge.allCases.map { ($0, config.slider($0).icon) })
    }

    func start() {
        touches.start(firstReading: { [weak self] in self?.log("trackpad reports touches") }) { [weak self] frame in
            self?.received(frame)
        }
        applyConfig()
        video.onStatus = { [weak self] in self?.videoMoved($0) }
        video.start()
        log("trackpads: \(touches.deviceCount), aspect \(touches.aspect)")
    }

    /// Whatever happens to the app, the pointer must never stay stuck.
    func freePointer() {
        CGAssociateMouseAndMouseCursorPosition(1)
        isFrozen = false
    }

    // MARK: - Hold key and touches

    private func received(_ frame: TouchFrame) {
        guard config.enabled else { return }
        if !engine.isHolding {
            guard let hold = frame.hold, !isSpent, !frame.fingers.isEmpty else { return }
            beginHold(hold, resting: frame.resting)
        }
        guard checkKey(isDown: frame.hold != nil) else { return }

        let wasBlocked = engine.isBlocked
        let events = engine.frame(frame.fingers, at: Self.now)
        if engine.isBlocked, !wasBlocked {
            log("\(frame.fingers.count) touches, left to macOS, sizes \(frame.fingers.map { ($0.size * 100).rounded() / 100 })")
        }
        sync()
        show(events)
    }

    private func beginHold(_ hold: Hold, resting: Set<Int32>) {
        worstDrift = 0
        misses = 0
        keyPresses = Self.count(.keyDown)
        clicks = Self.count(.leftMouseDown)
        engine.geometry.aspect = touches.aspect
        engine.holdBegan(resting: resting, drawing: hold == .full)
        touches.configure(key: config.holdKey, isActive: true)
        log("hold began, \(hold), \(resting.count) resting")
        if config.hud == .pad { refreshLevels() }

        // Notices the key going up when no finger is there to trigger a reading.
        watch?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self else { return }
            _ = self.checkKey(isDown: self.config.holdKey.held != nil)
        }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    /// How many key presses or clicks there have been since login. Only the number, never which key.
    private static func count(_ type: CGEventType) -> UInt32 {
        CGEventSource.counterForEventType(.hidSystemState, eventType: type)
    }

    /// True when the key turned out to be part of a normal shortcut, or of a ⌘-click the pad let through.
    private var isUsedElsewhere: Bool {
        if Self.count(.keyDown) != keyPresses { return true }
        let now = Self.count(.leftMouseDown)
        if now == clicks { return false }
        clicks = now
        return !shield.isVisible
    }

    /// Returns false when the pad should no longer react.
    private func checkKey(isDown: Bool) -> Bool {
        // Two readings in a row must agree that it is up, so one odd reading never cuts a gesture short.
        misses = isDown ? 0 : misses + 1
        if misses == 1 { return engine.isHolding }
        if !isDown {
            if engine.isHolding { log("hold ended, worst pointer drift \(worstDrift)") }
            stop(engine.holdEnded(at: Self.now))
            return false
        }
        if engine.isHolding, isUsedElsewhere {
            log("normal shortcut or click, pad dropped")
            isSpent = true
            touches.configure(key: config.holdKey, isActive: false)
            show(engine.abort())
            sync()
            hud.hide(after: 0)
        }
        return engine.isHolding
    }

    private func stop(_ events: [PadEvent]) {
        let wasHolding = watch != nil
        show(events)
        isSpent = false
        watch?.invalidate()
        watch = nil
        touches.configure(key: config.holdKey, isActive: false)
        sync()
        hud.model.activeZone = nil
        if wasHolding { hud.hide(after: hud.model.content == .empty ? 0 : 0.6) }
    }

    /// The trackpad was pressed down while the pad owns the click.
    private func pressed() {
        show(engine.mouseDown(at: Self.now).events)
    }

    // MARK: - Pointer

    private func sync() {
        if engine.ownsClicks {
            shield.raise()
        } else if engine.hasFinger || engine.isBlocked {
            shield.drop()
        } else {
            shield.dropSoon(after: engine.clickGrace)
        }

        if engine.isCapturing {
            if !isFrozen {
                anchor = CGEvent(source: nil)?.location ?? .zero
                isFrozen = true
                CGAssociateMouseAndMouseCursorPosition(0)
            }
            holdPointer()
        } else if isFrozen {
            freePointer()
        }
    }

    /// Cutting the link between finger and pointer should be enough. If the pointer still moves, put it back.
    private func holdPointer() {
        guard let p = CGEvent(source: nil)?.location else { return }
        let drift = hypot(p.x - anchor.x, p.y - anchor.y)
        guard drift > 0.5 else { return }
        worstDrift = max(worstDrift, drift)
        CGWarpMouseCursorPosition(anchor)
        CGAssociateMouseAndMouseCursorPosition(0)
    }

    // MARK: - What each touch does

    private func show(_ events: [PadEvent]) {
        for event in events {
            switch event {
            case .sliderTouched(let edge): beginSlider(edge)
            case .sliderMoved(let edge, let delta): moveSlider(edge, delta)
            case .sliderEnded:
                if case .video = scrub { video.end() }
                scrub = .idle
                hud.model.activeZone = nil
                settle(after: 0.7)
            case .buttonHover(let i):
                hud.model.activeZone = .button(i)
                display(.buttons(active: i, pressed: false))
            case .buttonFired(let i): fire(button: i)
            case .buttonCancelled:
                hud.model.activeZone = nil
                display(.buttons(active: nil, pressed: false))
                settle(after: 0.2)
            case .strokeBegan:
                hud.model.stroke = []
                hud.model.activeZone = .middle
                display(.stroke)
            case .strokePoint(let p):
                hud.model.stroke.append(p)
            case .strokeFinished(let points): finishStroke(points)
            case .strokeCancelled:
                hud.model.stroke = []
                hud.model.activeZone = nil
                settle(after: 0)
            }
        }
    }

    private func display(_ content: HudModel.Content) {
        hud.model.content = content
        if config.hud != .off { hud.model.showsPad = config.hud == .pad; hud.show() }
    }

    private func settle(after delay: Double) {
        if config.hud == .pad, engine.isHolding { return }
        hud.hide(after: delay)
    }

    private func tick(_ strength: TouchSource.Tick) {
        if config.haptics { touches.tick(strength) }
    }

    private func fire(button i: Int) {
        guard config.buttons.indices.contains(i) else { return }
        log("button \(i + 1): \(config.buttons[i].title)")
        tick(.firm)
        display(.buttons(active: i, pressed: true))
        perform(config.buttons[i])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self, self.hud.model.content == .buttons(active: i, pressed: true) else { return }
            self.hud.model.content = .buttons(active: i, pressed: false)
            self.hud.model.activeZone = nil
        }
        settle(after: 0.7)
    }

    private func finishStroke(_ points: [PadPoint]) {
        hud.model.activeZone = nil
        let shape = ShapeRecognizer.recognize(points)
        let action = shape.map { config.action(for: $0) } ?? .builtin(.none)
        log("shape: \(shape?.rawValue ?? "none"), \(points.count) points")
        if let shape, action != .builtin(.none) {
            tick(.firm)
            display(.text(icon: action.icon, "\(shape.title)  →  \(action.title)"))
            perform(action)
        } else {
            display(.text(icon: "questionmark", shape.map { "\($0.title) gör inget än" } ?? "Ingen träff"))
        }
        settle(after: 0.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            if self?.hud.model.content != .stroke { self?.hud.model.stroke = [] }
        }
    }

    // MARK: - Sliders

    /// One long slide along a side covers the whole range.
    private static let sideGain = 1.4
    /// Every seventh millimetre along the bottom skips five seconds.
    private static let scrubStep = 0.045
    private static let scrubSeconds = 5

    private func readLevel(_ action: SliderAction) -> Double? {
        switch action {
        case .volume: return Volume.isMuted ? 0 : Volume.level
        case .brightness: return Brightness.level
        default: return nil
        }
    }

    private func refreshLevels() {
        hud.model.levels = Dictionary(uniqueKeysWithValues: Edge.allCases.compactMap { edge in
            readLevel(config.slider(edge)).map { (edge, $0) }
        })
    }

    private func beginSlider(_ edge: Edge) {
        let action = config.slider(edge)
        log("slider \(edge.rawValue): \(action.rawValue)")
        steps = 0
        stepRemainder = 0
        lastMove = Self.now
        hud.model.activeZone = .slider(edge)
        level = readLevel(action)
        if let level {
            lastNotch = Int(level * 16)
            showLevel(action, edge, level)
        } else if action == .volume || action == .brightness {
            display(.text(icon: action.icon, "\(action.title) går inte att styra här"))
        } else {
            display(.text(icon: action.icon, action.title))
        }
    }

    private func moveSlider(_ edge: Edge, _ delta: Double) {
        let action = config.slider(edge)
        switch action {
        case .volume, .brightness:
            guard let old = level else { return }
            let new = max(0, min(1, old + delta * (edge == .bottom ? 1.2 : Self.sideGain)))
            guard new != old else { return }
            level = new
            if action == .volume { Volume.level = new } else { Brightness.level = new }
            let notch = Int(new * 16)
            if notch != lastNotch || new == 0 || new == 1 { tick(.light) }
            lastNotch = notch
            showLevel(action, edge, new)
        case .scrub:
            moveVideo(delta)
        case .none:
            break
        }
    }

    // MARK: - Video

    private static let chrome = "com.google.Chrome"

    private func moveVideo(_ delta: Double) {
        if case .idle = scrub {
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.chrome {
                scrub = .video(answered: false)
                let connected = video.isConnected
                log("video: extension \(connected ? "connected" : "missing")")
                video.begin()
                DispatchQueue.main.asyncAfter(deadline: .now() + (connected ? 0.5 : 0)) { [weak self] in
                    guard let self, case .video(answered: false) = self.scrub else { return }
                    self.display(.text(icon: "play.slash.fill",
                                       connected ? "Ingen YouTube-video här" : "Kantpad saknas i Chrome"))
                }
            } else {
                scrub = .steps
            }
        }
        if case .video = scrub {
            // A slow finger gets fine control, a quick one covers more, just like the pointer.
            let now = Self.now
            let speed = abs(delta) / max(0.004, now - lastMove)
            lastMove = now
            video.move(by: delta * min(1.4, 0.35 + speed * 1.2))
            // Small clicks under the finger, but only while the video really moves.
            stepRemainder += delta
            if abs(stepRemainder) >= Self.scrubStep {
                stepRemainder.formTruncatingRemainder(dividingBy: Self.scrubStep)
                if case .video(answered: true) = scrub, !videoAtEnd { tick(.light) }
            }
        } else {
            step(delta)
        }
    }

    private func videoMoved(_ status: VideoLink.Status) {
        // The extension stops half a second before the end.
        let atEnd = status.time <= 0.01 || status.time >= status.duration - 0.51
        if case .video(let answered) = scrub {
            if answered, atEnd, !videoAtEnd { tick(.firm) }
            scrub = .video(answered: true)
        }
        videoAtEnd = atEnd
        display(.position(time: status.time, duration: status.duration))
        if case .idle = scrub { settle(after: 0.7) }
    }

    /// Players outside Chrome only take jumps of a few seconds.
    private func step(_ delta: Double) {
        stepRemainder += delta
        while abs(stepRemainder) >= Self.scrubStep {
            let forward = stepRemainder > 0
            stepRemainder -= forward ? Self.scrubStep : -Self.scrubStep
            steps += forward ? 1 : -1
            tick(.light)
            Media.skip(seconds: forward ? Self.scrubSeconds : -Self.scrubSeconds)
        }
        display(.text(icon: steps < 0 ? "backward.fill" : "forward.fill",
                      steps == 0 ? "Spola" : "\(steps > 0 ? "+" : "−")\(abs(steps) * Self.scrubSeconds) s"))
    }

    /// Chrome ignores the system's skip command, so there the extension does it.
    private func perform(_ action: PadAction) {
        let inChrome = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.chrome
        switch action {
        case .builtin(.skipForward) where inChrome && video.isConnected: video.skip(seconds: 15)
        case .builtin(.skipBackward) where inChrome && video.isConnected: video.skip(seconds: -15)
        default: action.perform()
        }
    }

    private func showLevel(_ action: SliderAction, _ edge: Edge, _ value: Double) {
        hud.model.levels[edge] = value
        display(.level(icon: Self.icon(action, value), value: value))
    }

    static func icon(_ action: SliderAction, _ value: Double) -> String {
        guard action == .volume else { return value < 0.5 ? "sun.min.fill" : "sun.max.fill" }
        switch value {
        case 0: return "speaker.slash.fill"
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }

    /// Off unless `defaults write local.kantpad debugLog -bool true`. Never records where a finger was.
    func log(_ text: @autoclosure () -> String) {
        guard Self.logs else { return }
        let url = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/Kantpad.log")
        let line = Data("\(Date().formatted(.iso8601)) \(text())\n".utf8)
        if let file = try? FileHandle(forWritingTo: url) {
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: line)
            try? file.close()
        } else {
            try? line.write(to: url)
        }
    }
}
