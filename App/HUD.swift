import AppKit
import SwiftUI

struct HudButton: Equatable {
    var icon: String
    var title: String
}

final class HudModel: ObservableObject {
    enum Content: Equatable {
        case empty
        case level(icon: String, value: Double)
        case text(icon: String, String)
        case position(time: Double, duration: Double)
        case buttons(active: Int?, pressed: Bool)
        case stroke
    }

    @Published var content = Content.empty
    @Published var stroke: [PadPoint] = []
    @Published var showsPad = false
    @Published var activeZone: Zone?
    @Published var buttons: [HudButton] = []
    @Published var sliderIcons: [Edge: String] = [:]
    @Published var levels: [Edge: Double] = [:]
    @Published var geometry = PadGeometry()
}

private let glow = Color(red: 0.30, green: 0.90, blue: 0.86)

private struct Glass: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(white: 0.09).opacity(0.92)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.14)))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
}

struct HudView: View {
    @ObservedObject var model: HudModel

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            pill
            if model.showsPad { PadPicture(model: model) }
        }
        .padding(30)
        .frame(width: HudPanel.size.width, height: HudPanel.size.height)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var pill: some View {
        switch model.content {
        case .empty:
            EmptyView()
        case .level(let icon, let value):
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).frame(width: 26)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.20))
                    Capsule().fill(.white).frame(width: 170 * value)
                }
                .frame(width: 170, height: 6)
                Text("\(Int((value * 100).rounded()))")
                    .font(.system(size: 15, weight: .medium).monospacedDigit())
                    .frame(width: 32, alignment: .trailing)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).frame(height: 46)
            .modifier(Glass(radius: 23))
        case .position(let time, let duration):
            HStack(spacing: 14) {
                Image(systemName: "play.rectangle.fill").font(.system(size: 17, weight: .semibold)).frame(width: 26)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.20))
                    Capsule().fill(glow).frame(width: 260 * max(0, min(1, time / duration)))
                }
                .frame(width: 260, height: 6)
                Text("\(clock(time)) / \(clock(duration))")
                    .font(.system(size: 15, weight: .medium).monospacedDigit()).fixedSize()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).frame(height: 46)
            .modifier(Glass(radius: 23))
        case .text(let icon, let text):
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                Text(text).font(.system(size: 15, weight: .medium).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20).frame(height: 46)
            .modifier(Glass(radius: 23))
        case .buttons(let active, let pressed):
            if !model.showsPad {
                HStack(spacing: 6) {
                    ForEach(Array(model.buttons.enumerated()), id: \.offset) { i, b in
                        VStack(spacing: 5) {
                            Image(systemName: b.icon).font(.system(size: 17, weight: .semibold)).frame(height: 20)
                            Text(b.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                        }
                        .foregroundStyle(i == active && pressed ? .black : .white.opacity(i == active ? 1 : 0.6))
                        .frame(width: model.buttons.count > 5 ? 74 : 96, height: 56)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(i == active ? (pressed ? glow : .white.opacity(0.20)) : .clear))
                    }
                }
                .padding(7)
                .modifier(Glass(radius: 19))
            }
        case .stroke:
            if !model.showsPad {
                StrokeLine(points: model.stroke, aspect: model.geometry.aspect)
                    .frame(width: 130 * model.geometry.aspect, height: 130)
                    .modifier(Glass(radius: 20))
            }
        }
    }
}

func clock(_ seconds: Double) -> String {
    let s = Int(max(0, seconds))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

private struct StrokeLine: View {
    var points: [PadPoint]
    var aspect: Double

    var body: some View {
        Canvas { context, size in
            guard points.count > 1 else { return }
            var path = Path()
            for (i, p) in points.enumerated() {
                let q = CGPoint(x: p.x / aspect * size.width, y: (1 - p.y) * size.height)
                if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
            }
            let style = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 6))
                layer.stroke(path, with: .color(glow.opacity(0.7)), style: style)
            }
            context.stroke(path, with: .color(glow), style: style)
        }
    }
}

/// The whole trackpad, with the part under the finger lit up.
private struct PadPicture: View {
    @ObservedObject var model: HudModel
    private let height: CGFloat = 210

    var body: some View {
        let g = model.geometry
        let width = height * g.aspect
        let top = g.buttonCount > 0 ? height * g.topHeight : 0
        let side = width * g.sideWidth, bottom = height * g.bottomHeight
        let gap: CGFloat = 4

        ZStack(alignment: .topLeading) {
            StrokeLine(points: model.stroke, aspect: g.aspect)

            ForEach(Array(model.buttons.enumerated()), id: \.offset) { i, b in
                let w = width / CGFloat(max(1, model.buttons.count))
                part(lit: model.activeZone == .button(i)) {
                    Image(systemName: b.icon).font(.system(size: 13, weight: .semibold))
                }
                .frame(width: w - gap * 2, height: top - gap * 2)
                .offset(x: CGFloat(i) * w + gap, y: gap)
            }
            if g.enabledEdges.contains(.left) {
                slider(.left).frame(width: side - gap * 2, height: height - top - gap * 2)
                    .offset(x: gap, y: top + gap)
            }
            if g.enabledEdges.contains(.right) {
                slider(.right).frame(width: side - gap * 2, height: height - top - gap * 2)
                    .offset(x: width - side + gap, y: top + gap)
            }
            if g.enabledEdges.contains(.bottom) {
                slider(.bottom).frame(width: width - side * 2 - gap * 2, height: bottom - gap * 2)
                    .offset(x: side + gap, y: height - bottom + gap)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .modifier(Glass(radius: 16))
    }

    private func slider(_ edge: Edge) -> some View {
        let lit = model.activeZone == .slider(edge)
        return GeometryReader { box in
            ZStack(alignment: .bottom) {
                part(lit: lit) { Color.clear }
                if edge != .bottom, let level = model.levels[edge] {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill((lit ? glow : .white).opacity(lit ? 0.55 : 0.16))
                        .frame(height: max(16, box.size.height * level))
                }
                Image(systemName: model.sliderIcons[edge] ?? "circle")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: edge == .bottom ? .infinity : nil)
                    .padding(.bottom, edge == .bottom ? 0 : 8)
            }
        }
    }

    private func part<V: View>(lit: Bool, @ViewBuilder _ content: () -> V) -> some View {
        content()
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(lit ? glow.opacity(0.35) : .white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(lit ? glow : .white.opacity(0.10), lineWidth: lit ? 1.5 : 1))
            .shadow(color: lit ? glow.opacity(0.8) : .clear, radius: 8)
    }
}

/// A see-through window that never takes focus or clicks and follows onto every desktop.
final class HudPanel: NSPanel {
    static let size = CGSize(width: 720, height: 380)
    let model = HudModel()
    private var hideWork: DispatchWorkItem?
    private var targetAlpha: CGFloat = 0

    init() {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        alphaValue = 0
        contentView = NSHostingView(rootView: HudView(model: model))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show() {
        hideWork?.cancel()
        hideWork = nil
        if !isVisible {
            let mouse = NSEvent.mouseLocation
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
                setFrameOrigin(CGPoint(x: screen.frame.midX - Self.size.width / 2, y: screen.visibleFrame.minY + 20))
            }
            orderFrontRegardless()
        }
        fade(to: 1, 0.10)
    }

    func hide(after delay: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.fade(to: 0, 0.22) }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func fade(to alpha: CGFloat, _ duration: Double) {
        guard targetAlpha != alpha else { return }
        targetAlpha = alpha
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().alphaValue = alpha
        } completionHandler: { [weak self] in
            guard let self, self.targetAlpha == 0 else { return }
            self.orderOut(nil)
            self.model.content = .empty
            self.model.stroke = []
        }
    }
}
