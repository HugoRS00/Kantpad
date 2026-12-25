import Foundation

enum Shape: String, Codable, CaseIterable {
    case circle, tick, zed, caret
    case swipeUp, swipeDown, swipeLeft, swipeRight
}

/// Recognizes a one-finger drawing. Direction matters, so a Z is never read as an N.
enum ShapeRecognizer {
    private static let samples = 64
    private static let maxDistance = 0.15
    private static let minMargin = 0.02

    private static let templates: [(Shape, [PadPoint])] = {
        func t(_ s: Shape, _ p: [(Double, Double)]) -> (Shape, [PadPoint]) {
            (s, normalize(resample(p.map { PadPoint(x: $0.0, y: $0.1) }, samples)))
        }
        return [
            t(.tick, [(0, 0.4), (0.35, 0), (1, 1)]),
            t(.tick, [(0, 0.3), (0.35, 0), (1.2, 0.8)]),
            t(.tick, [(0, 0.5), (0.25, 0), (0.7, 1)]),
            t(.zed, [(0, 1), (1, 1), (0, 0), (1, 0)]),
            t(.zed, [(0, 1), (1.5, 1), (0, 0), (1.5, 0)]),
            t(.zed, [(0, 1), (0.65, 1), (0, 0), (0.65, 0)]),
            t(.caret, [(0, 0), (0.5, 1), (1, 0)]),
            t(.caret, [(0, 0), (0.8, 1), (1.6, 0)]),
            t(.caret, [(0, 0), (0.3, 1), (0.6, 0)]),
        ]
    }()

    static func recognize(_ raw: [PadPoint]) -> Shape? {
        let length = pathLength(raw)
        guard raw.count >= 4, length >= 0.2 else { return nil }
        let points = resample(raw, samples)

        let dx = points.last!.x - points.first!.x, dy = points.last!.y - points.first!.y
        if hypot(dx, dy) / length > 0.92 { return swipe(dx, dy) }
        if isCircle(points) { return .circle }

        let candidate = normalize(points)
        let candidateLength = pathLength(candidate)
        var best: [Shape: Double] = [:]
        for (shape, template) in templates {
            let ratio = candidateLength / pathLength(template)
            guard ratio > 0.7, ratio < 1.4 else { continue }
            let d = zip(candidate, template)
                .reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) } / Double(samples)
            best[shape] = min(best[shape] ?? .infinity, d)
        }
        let ranked = best.sorted { $0.value < $1.value }
        guard let first = ranked.first, first.value < maxDistance else { return nil }
        if ranked.count > 1, ranked[1].value - first.value < minMargin { return nil }
        return first.key
    }

    /// Within about 27 degrees of an axis. A diagonal is ambiguous, so it does nothing.
    private static func swipe(_ dx: Double, _ dy: Double) -> Shape? {
        if abs(dy) > 2 * abs(dx) { return dy > 0 ? .swipeUp : .swipeDown }
        if abs(dx) > 2 * abs(dy) { return dx > 0 ? .swipeRight : .swipeLeft }
        return nil
    }

    private static func isCircle(_ p: [PadPoint]) -> Bool {
        let xs = p.map(\.x), ys = p.map(\.y)
        let w = xs.max()! - xs.min()!, h = ys.max()! - ys.min()!
        guard min(w, h) > 0, max(w, h) / min(w, h) < 2 else { return false }
        let cx = (xs.max()! + xs.min()!) / 2, cy = (ys.max()! + ys.min()!) / 2

        // Distance to the middle, measured in units of the oval's own radii.
        let radii = p.map { hypot(($0.x - cx) / (w / 2), ($0.y - cy) / (h / 2)) }
        let mean = radii.reduce(0, +) / Double(radii.count)
        let spread = sqrt(radii.reduce(0) { $0 + pow($1 - mean, 2) } / Double(radii.count))
        guard spread / mean < 0.16 else { return false }

        var sweep = 0.0
        for i in 1..<p.count {
            var d = atan2(p[i].y - cy, p[i].x - cx) - atan2(p[i - 1].y - cy, p[i - 1].x - cx)
            if d > .pi { d -= 2 * .pi }
            if d < -.pi { d += 2 * .pi }
            sweep += d
        }
        let turns = abs(sweep) / (2 * .pi)
        return turns > 0.8 && turns < 1.4
    }

    private static func pathLength(_ p: [PadPoint]) -> Double {
        zip(p, p.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    /// Spreads `n` points evenly along the path, so drawing speed does not matter.
    private static func resample(_ p: [PadPoint], _ n: Int) -> [PadPoint] {
        let step = pathLength(p) / Double(n - 1)
        guard step > 0 else { return Array(repeating: p[0], count: n) }
        var out = [p[0]]
        var previous = p[0]
        var carried = 0.0
        var i = 1
        while i < p.count, out.count < n {
            let d = hypot(p[i].x - previous.x, p[i].y - previous.y)
            if carried + d >= step, d > 0 {
                let f = (step - carried) / d
                previous = PadPoint(x: previous.x + f * (p[i].x - previous.x),
                                    y: previous.y + f * (p[i].y - previous.y))
                out.append(previous)
                carried = 0
            } else {
                carried += d
                previous = p[i]
                i += 1
            }
        }
        while out.count < n { out.append(p.last!) }
        return out
    }

    private static func normalize(_ p: [PadPoint]) -> [PadPoint] {
        let xs = p.map(\.x), ys = p.map(\.y)
        let size = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!, 1e-9)
        let cx = xs.reduce(0, +) / Double(p.count), cy = ys.reduce(0, +) / Double(p.count)
        return p.map { PadPoint(x: ($0.x - cx) / size, y: ($0.y - cy) / size) }
    }
}
