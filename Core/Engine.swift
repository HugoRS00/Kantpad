import Foundation

/// One finger on the pad. x runs left to right, y runs bottom to top, both 0...1.
struct PadTouch: Equatable {
    var id: Int32
    var x: Double
    var y: Double
    /// Contact area as the hardware reports it. A palm is larger than a fingertip.
    var size = 0.0
}

struct PadPoint: Equatable {
    var x: Double
    var y: Double
}

enum Edge: String, Codable, CaseIterable {
    case left, right, bottom
}

enum Zone: Equatable {
    case slider(Edge)
    case button(Int)
    case middle
    /// A part the user turned off: macOS keeps it.
    case off
}

struct PadGeometry {
    var sideWidth = 0.10
    var topHeight = 0.18
    var bottomHeight = 0.14
    var buttonCount = 3
    var enabledEdges: Set<Edge> = [.left, .right, .bottom]
    /// Width divided by height of the physical pad. Shapes need it to stay undistorted.
    var aspect = 1.625

    func zone(x: Double, y: Double) -> Zone {
        if y > 1 - topHeight, buttonCount > 0 { return .button(buttonIndex(x: x)) }
        if x < sideWidth { return enabledEdges.contains(.left) ? .slider(.left) : .off }
        if x > 1 - sideWidth { return enabledEdges.contains(.right) ? .slider(.right) : .off }
        if y < bottomHeight { return enabledEdges.contains(.bottom) ? .slider(.bottom) : .off }
        return .middle
    }

    func buttonIndex(x: Double) -> Int {
        max(0, min(buttonCount - 1, Int(x * Double(buttonCount))))
    }
}

enum PadEvent: Equatable {
    case sliderTouched(Edge)
    /// Movement since the last event, as a share of the pad's height (sides) or width (bottom).
    case sliderMoved(Edge, Double)
    case sliderEnded(Edge)
    case buttonHover(Int)
    case buttonFired(Int)
    case buttonCancelled
    case strokeBegan
    case strokePoint(PadPoint)
    /// Points are aspect corrected: x runs 0...aspect.
    case strokeFinished([PadPoint])
    case strokeCancelled
}

/// Turns raw finger positions into slider, button and drawing events while the key is held.
/// Pure logic with no system calls, so it can be tested with made-up touches.
final class PadEngine {
    var geometry = PadGeometry()

    /// How far a finger travels before it counts as a slide or a drawing.
    let sliderDeadZone = 0.02
    let strokeDeadZone = 0.035
    /// A tap-to-click arrives after the finger has lifted, so clicks stay ours for a moment.
    let clickGrace = 0.45

    private struct Track {
        var id: Int32
        var zone: Zone
        var start: PadPoint
        var last: PadPoint
        var moved = false
        var fresh: Bool
        var consumed = false
        var hover: Int?
        var points: [PadPoint] = []
    }

    private enum Phase {
        case idle
        /// macOS has this touch until every finger lifts.
        case blocked
        case tracking(Track)
    }

    private var phase: Phase = .idle
    private(set) var isHolding = false
    private var isDrawingAllowed = true
    /// Fingers that lay on the pad before the key went down.
    private var resting: Set<Int32> = []
    private var lastOwnedLift = -Double.infinity

    /// True while a finger belongs to the pad, which is when the pointer must stand still.
    var isCapturing: Bool {
        guard isHolding, case .tracking(let t) = phase else { return false }
        return t.zone != .off
    }

    /// True when macOS owns the touch, usually because a second finger is down.
    var isBlocked: Bool {
        if case .blocked = phase { return isHolding }
        return false
    }

    /// True while a click belongs to the pad and must not reach the app under the pointer.
    var ownsClicks: Bool {
        guard isHolding, case .tracking(let t) = phase else { return false }
        switch t.zone {
        case .slider, .button: return true
        case .middle: return t.moved
        case .off: return false
        }
    }

    var hasFinger: Bool {
        if case .tracking = phase { return isHolding }
        return false
    }

    /// Without `drawing` the middle stays the Mac's, and so does a finger that was already on the pad.
    func holdBegan(resting: Set<Int32> = [], drawing: Bool = true) {
        isHolding = true
        isDrawingAllowed = drawing
        self.resting = resting
        phase = .idle
    }

    func holdEnded(at time: Double) -> [PadEvent] {
        guard isHolding else { return [] }
        var events: [PadEvent] = []
        if case .tracking(let t) = phase {
            if case .button = t.zone {
                events = t.consumed ? [] : [.buttonCancelled]
                noteLift(t, at: time)
            } else {
                events = finish(t, at: time)
            }
        }
        isHolding = false
        phase = .idle
        return events
    }

    /// The key turned out to be part of a normal shortcut. Drop everything without firing.
    func abort() -> [PadEvent] {
        var events: [PadEvent] = []
        if case .tracking(let t) = phase { events = cancel(t) }
        isHolding = false
        phase = .idle
        return events
    }

    func frame(_ touches: [PadTouch], at time: Double) -> [PadEvent] {
        guard isHolding else { return [] }
        resting.formIntersection(touches.map(\.id))

        if touches.isEmpty {
            defer { phase = .idle }
            if case .tracking(let t) = phase { return finish(t, at: time) }
            return []
        }

        if touches.count > 1 {
            defer { phase = .blocked }
            if case .tracking(let t) = phase { return cancel(t) }
            return []
        }

        let touch = touches[0]
        switch phase {
        case .blocked:
            return []
        case .idle:
            return begin(touch, at: time)
        case .tracking(let t):
            if t.id != touch.id { return finish(t, at: time) + begin(touch, at: time) }
            return move(t, to: touch)
        }
    }

    /// A click arrived. `swallow` tells the caller whether macOS should never see it.
    func mouseDown(at time: Double) -> (swallow: Bool, events: [PadEvent]) {
        if isHolding, case .tracking(var t) = phase {
            switch t.zone {
            case .slider:
                return (true, [])
            case .button:
                guard !t.consumed, let index = t.hover else { return (true, []) }
                t.consumed = true
                phase = .tracking(t)
                return (true, [.buttonFired(index)])
            case .middle:
                if t.moved { return (true, []) }
                phase = .blocked
                return (false, [])
            case .off:
                return (false, [])
            }
        }
        return (time - lastOwnedLift < clickGrace, [])
    }

    // MARK: - One finger's life

    private func begin(_ touch: PadTouch, at time: Double) -> [PadEvent] {
        if !isDrawingAllowed, resting.contains(touch.id) {
            phase = .blocked
            return []
        }
        var zone = geometry.zone(x: touch.x, y: touch.y)
        if zone == .middle, !isDrawingAllowed { zone = .off }
        let point = PadPoint(x: touch.x, y: touch.y)
        var t = Track(id: touch.id, zone: zone, start: point, last: point,
                      fresh: !resting.contains(touch.id))
        var events: [PadEvent] = []
        switch zone {
        case .slider(let edge):
            events = [.sliderTouched(edge)]
        case .button(let index):
            // A finger that already rested here must lift and come back before it can press.
            if t.fresh {
                t.hover = index
                events = [.buttonHover(index)]
            }
        case .middle:
            t.points = [corrected(point)]
        case .off:
            break
        }
        phase = .tracking(t)
        return events
    }

    private func move(_ track: Track, to touch: PadTouch) -> [PadEvent] {
        var t = track
        let point = PadPoint(x: touch.x, y: touch.y)
        var events: [PadEvent] = []

        switch t.zone {
        case .slider(let edge):
            let along: (PadPoint) -> Double = { edge == .bottom ? $0.x : $0.y }
            if !t.moved {
                if abs(along(point) - along(t.start)) >= sliderDeadZone { t.moved = true }
            } else {
                let delta = along(point) - along(t.last)
                if delta != 0 { events = [.sliderMoved(edge, delta)] }
            }

        case .button:
            guard !t.consumed, t.fresh else { break }
            // Slack below the row, so a finger near the line does not flicker in and out.
            let inside = point.y > 1 - geometry.topHeight - 0.04
            let now = inside ? geometry.buttonIndex(x: point.x) : nil
            if now != t.hover {
                t.hover = now
                events = [now.map { .buttonHover($0) } ?? .buttonCancelled]
            }

        case .middle:
            let p = corrected(point)
            t.points.append(p)
            if !t.moved {
                let s = corrected(t.start)
                if hypot(p.x - s.x, p.y - s.y) >= strokeDeadZone {
                    t.moved = true
                    events = [.strokeBegan] + t.points.map { .strokePoint($0) }
                }
            } else {
                events = [.strokePoint(p)]
            }

        case .off:
            break
        }

        t.last = point
        phase = .tracking(t)
        return events
    }

    private func finish(_ t: Track, at time: Double) -> [PadEvent] {
        noteLift(t, at: time)
        switch t.zone {
        case .slider(let edge):
            return [.sliderEnded(edge)]
        case .button:
            guard !t.consumed, let index = t.hover else { return [] }
            return [.buttonFired(index)]
        case .middle:
            return t.moved ? [.strokeFinished(t.points)] : []
        case .off:
            return []
        }
    }

    private func cancel(_ t: Track) -> [PadEvent] {
        switch t.zone {
        case .slider(let edge): return [.sliderEnded(edge)]
        case .button: return t.consumed || t.hover == nil ? [] : [.buttonCancelled]
        case .middle: return t.moved ? [.strokeCancelled] : []
        case .off: return []
        }
    }

    private func noteLift(_ t: Track, at time: Double) {
        switch t.zone {
        case .slider, .button: lastOwnedLift = time
        case .middle: if t.moved { lastOwnedLift = time }
        case .off: break
        }
    }

    private func corrected(_ p: PadPoint) -> PadPoint {
        PadPoint(x: p.x * geometry.aspect, y: p.y)
    }
}
