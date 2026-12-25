import AppKit

/// A small see-through window under the pointer that catches clicks meant for the pad.
/// Without it, a tap on a pad button would also click whatever the pointer happens to rest on.
final class Shield: NSPanel {
    private static let side: CGFloat = 60
    private var hideWork: DispatchWorkItem?

    init(onPress: @escaping () -> Void) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Self.side, height: Self.side),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = NSColor(white: 0, alpha: 0.01)
        hasShadow = false
        ignoresMouseEvents = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = Catcher(onPress: onPress)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func raise() {
        hideWork?.cancel()
        hideWork = nil
        guard !isVisible else { return }
        let p = NSEvent.mouseLocation
        setFrameOrigin(CGPoint(x: p.x - Self.side / 2, y: p.y - Self.side / 2))
        orderFrontRegardless()
    }

    func drop() {
        hideWork?.cancel()
        hideWork = nil
        orderOut(nil)
    }

    /// A tap-to-click arrives after the finger has lifted, so the window stays a moment longer.
    func dropSoon(after delay: Double) {
        guard isVisible, hideWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.drop() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private final class Catcher: NSView {
        let onPress: () -> Void
        init(onPress: @escaping () -> Void) { self.onPress = onPress; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onPress() }
        override func rightMouseDown(with event: NSEvent) { onPress() }
    }
}
