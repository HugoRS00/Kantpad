import Foundation

var failures = 0, checks = 0
func expect(_ ok: Bool, _ what: String, line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL line \(line): \(what)") }
}

/// Drives the engine the way the trackpad does: about 100 frames a second.
final class Rig {
    let e = PadEngine()
    var now = 100.0
    var log: [PadEvent] = []
    func hold(resting: Set<Int32> = [], drawing: Bool = true) { e.holdBegan(resting: resting, drawing: drawing); now += 0.01 }
    func touch(_ x: Double, _ y: Double, id: Int32 = 1) { put([PadTouch(id: id, x: x, y: y)]) }
    func put(_ t: [PadTouch]) { log += e.frame(t, at: now); now += 0.01 }
    func lift() { put([]) }
    func slide(_ a: (Double, Double), _ b: (Double, Double), steps: Int = 40) {
        for i in 0...steps {
            let f = Double(i) / Double(steps)
            touch(a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f)
        }
    }
    func moved(_ edge: Edge) -> Double {
        log.reduce(0) { if case .sliderMoved(edge, let d) = $1 { return $0 + d }; return $0 }
    }
    var fired: [Int] { log.compactMap { if case .buttonFired(let i) = $0 { return i }; return nil } }
}

// Without the key nothing happens
do { let r = Rig(); r.slide((0.95, 0.2), (0.95, 0.7)); r.lift()
    expect(r.log.isEmpty && !r.e.isCapturing, "no events without the key") }

// Sliders
do { let r = Rig(); r.hold(); r.slide((0.95, 0.2), (0.95, 0.7))
    expect(r.e.isCapturing, "pointer held during slide")
    r.lift()
    expect(r.log.first == .sliderTouched(.right), "right edge touched")
    expect(abs(r.moved(.right) - 0.5) < 0.04, "right slide up is about +0.5, got \(r.moved(.right))")
    expect(r.log.last == .sliderEnded(.right), "right edge ended")
    expect(!r.e.isCapturing, "pointer free after lift") }
do { let r = Rig(); r.hold(); r.slide((0.05, 0.7), (0.05, 0.2)); r.lift()
    expect(r.moved(.left) < -0.45, "left slide down is negative") }
do { let r = Rig(); r.hold(); r.slide((0.3, 0.05), (0.8, 0.05)); r.lift()
    expect(r.moved(.bottom) > 0.45, "bottom slide right is positive") }
do { let r = Rig(); r.hold(); r.slide((0.95, 0.3), (0.5, 0.6)); r.lift()
    expect(r.moved(.right) > 0.2 && !r.log.contains(.strokeBegan), "a slide stays a slide when it drifts inwards") }
do { let r = Rig(); r.hold(); r.touch(0.95, 0.5); r.touch(0.951, 0.505); r.lift()
    expect(r.moved(.right) == 0, "a resting finger does not change the volume") }

// Buttons
do { let r = Rig(); r.hold(); r.touch(0.1, 0.95); r.touch(0.1, 0.95); r.lift()
    expect(r.fired == [0], "tap on the first button") }
do { let r = Rig(); r.hold(); r.touch(0.5, 0.95); r.lift(); r.touch(0.9, 0.95, id: 2); r.lift()
    expect(r.fired == [1, 2], "two buttons in a row") }
do { let r = Rig(); r.hold(); r.slide((0.1, 0.95), (0.5, 0.95)); r.lift()
    expect(r.fired == [1], "slide along the row picks the last button") }
do { let r = Rig(); r.hold(); r.slide((0.5, 0.95), (0.5, 0.5)); r.lift()
    expect(r.fired.isEmpty && r.log.last == .buttonCancelled, "slide off the row cancels") }
do { let r = Rig(); r.hold(); r.touch(0.5, 0.95)
    let c = r.e.mouseDown(at: r.now); r.log += c.events; r.lift()
    expect(c.swallow && r.fired == [1], "a hard press fires once, not again on lift") }
do { let r = Rig(); r.hold(); r.touch(0.5, 0.95); r.lift(); r.now += 0.2
    let c = r.e.mouseDown(at: r.now)
    expect(c.swallow && c.events.isEmpty, "late tap-to-click is swallowed") }
do { let r = Rig(); r.hold(resting: [1]); r.touch(0.5, 0.95); r.lift()
    expect(r.fired.isEmpty, "a finger already resting on a button does not press it")
    r.touch(0.5, 0.95); r.lift()
    expect(r.fired == [1], "but it does once it has lifted and come back") }
do { let r = Rig(); r.hold(); r.touch(0.5, 0.95); r.log += r.e.holdEnded(at: r.now)
    expect(r.fired.isEmpty, "letting go of the key cancels the button") }

// Which clicks are ours
do { let r = Rig(); r.hold(); r.touch(0.5, 0.95); expect(r.e.ownsClicks, "clicks on a button are ours"); r.lift()
    expect(!r.e.ownsClicks, "and not after lifting")
    r.touch(0.5, 0.5); expect(!r.e.ownsClicks && r.e.hasFinger, "a still finger in the middle may click")
    r.slide((0.5, 0.5), (0.7, 0.5)); expect(r.e.ownsClicks, "a drawing may not") }

// The Mac keeps what is the Mac's
do { let r = Rig(); r.hold(); r.touch(0.5, 0.5); r.lift()
    expect(r.log.isEmpty && !r.e.mouseDown(at: r.now).swallow, "a tap in the middle is a click") }
do { let r = Rig(); r.hold(); r.touch(0.5, 0.5)
    expect(!r.e.mouseDown(at: r.now).swallow && !r.e.isCapturing, "a press in the middle hands the finger to macOS")
    r.slide((0.5, 0.5), (0.8, 0.5)); r.lift()
    expect(r.log.isEmpty, "a drag after that draws nothing") }
do { let r = Rig(); r.hold(); r.touch(0.95, 0.5)
    for i in 0..<30 { r.put([PadTouch(id: 1, x: 0.95, y: 0.5 + Double(i) / 100), PadTouch(id: 2, x: 0.8, y: 0.5 + Double(i) / 100)]) }
    expect(!r.e.isCapturing && r.moved(.right) == 0, "two fingers scroll as usual")
    r.touch(0.95, 0.9); expect(!r.e.isCapturing, "still the Mac's until all fingers lift")
    r.lift(); r.touch(0.95, 0.5); expect(r.e.isCapturing, "back to normal after lifting") }
do { let r = Rig(); r.hold(); r.touch(0.5, 0.95); r.log += r.e.abort(); r.lift()
    expect(r.fired.isEmpty && !r.e.isHolding, "a normal shortcut drops everything") }
do { let r = Rig(); r.e.geometry.enabledEdges = [.right]; r.hold(); r.slide((0.05, 0.2), (0.05, 0.7))
    expect(r.log.isEmpty && !r.e.isCapturing, "a part that is off belongs to macOS") }

// Left command: edges and buttons are ours, the rest is the Mac's
do { let r = Rig(); r.hold(drawing: false); r.slide((0.5, 0.3), (0.5, 0.7))
    expect(r.log.isEmpty && !r.e.isCapturing && !r.e.ownsClicks, "the pointer moves as usual in the middle"); r.lift()
    r.slide((0.5, 0.3), (0.98, 0.3)); expect(r.log.isEmpty && !r.e.isCapturing, "also when it runs out over an edge"); r.lift()
    r.slide((0.95, 0.2), (0.95, 0.7)); r.lift(); expect(r.moved(.right) > 0.4, "the edge still works") }
do { let r = Rig(); r.hold(resting: [1], drawing: false); r.slide((0.95, 0.2), (0.95, 0.7))
    expect(r.log.isEmpty && !r.e.isCapturing && !r.e.ownsClicks, "a finger already on the pad stays the Mac's"); r.lift()
    r.touch(0.5, 0.95); r.lift(); expect(r.fired == [1], "until it lifts and comes back") }

// Drawing
do { let r = Rig(); r.hold(); r.slide((0.5, 0.25), (0.5, 0.7)); r.lift()
    if case .strokeFinished(let p)? = r.log.last { expect(ShapeRecognizer.recognize(p) == .swipeUp, "swipe up") }
    else { expect(false, "stroke finished") }
    expect(r.e.mouseDown(at: r.now).swallow, "a drawing never ends in a click") }

// Recognizer, with hand shake
var seed: UInt64 = 42
func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) * 2 - 1 }
func line(_ c: [(Double, Double)], shake: Double, scale: Double = 0.5, per: Int = 25) -> [PadPoint] {
    var out: [PadPoint] = []
    for (a, b) in zip(c, c.dropFirst()) { for i in 0..<per {
        let f = Double(i) / Double(per)
        out.append(PadPoint(x: 0.4 + scale * (a.0 + (b.0 - a.0) * f) + rnd() * shake, y: 0.2 + scale * (a.1 + (b.1 - a.1) * f) + rnd() * shake))
    } }
    return out
}
func oval(start: Double, sweep: Double, rx: Double, ry: Double, shake: Double) -> [PadPoint] {
    (0...70).map { let a = start + sweep * Double($0) / 70
        return PadPoint(x: 0.8 + rx * cos(a) + rnd() * shake, y: 0.5 + ry * sin(a) + rnd() * shake) }
}
var hits: [Shape: Int] = [:]
let rounds = 200
for _ in 0..<rounds {
    let j = { rnd() * 0.1 }, s = 0.4 + rnd() * 0.1
    let made: [(Shape, [PadPoint])] = [
        (.circle, oval(start: rnd() * .pi, sweep: (rnd() > 0 ? 1 : -1) * (2 * .pi * (1 + rnd() * 0.12)), rx: 0.2 + rnd() * 0.04, ry: 0.2 + rnd() * 0.04, shake: 0.003)),
        (.tick, line([(0 + j(), 0.4 + j()), (0.35 + j(), 0), (1 + j(), 1 + j())], shake: 0.003, scale: s)),
        (.zed, line([(0 + j(), 1 + j()), (1 + j(), 1 + j()), (0 + j(), 0 + j()), (1 + j(), 0 + j())], shake: 0.003, scale: s)),
        (.caret, line([(0 + j(), 0 + j()), (0.5 + j(), 1 + j()), (1 + j(), 0 + j())], shake: 0.003, scale: s)),
        (.swipeLeft, line([(1, 0.5 + j()), (0, 0.5 + j())], shake: 0.002, scale: s)),
        (.swipeDown, line([(0.5 + j(), 1), (0.5 + j(), 0)], shake: 0.002, scale: s)),
    ]
    for (want, p) in made { if ShapeRecognizer.recognize(p) == want { hits[want, default: 0] += 1 } }
}
for (shape, n) in hits.sorted(by: { $0.key.rawValue < $1.key.rawValue }) { print("  \(shape.rawValue): \(n)/\(rounds)") }
for s in [Shape.circle, .tick, .zed, .caret, .swipeLeft, .swipeDown] {
    expect((hits[s] ?? 0) >= rounds * 95 / 100, "\(s) recognized in 95% of shaky drawings") }

var wrong = 0
for _ in 0..<500 {
    var p = [PadPoint(x: 0.8, y: 0.5)]; var a = 0.0
    for _ in 0..<80 { a += rnd() * 1.2; p.append(PadPoint(x: p.last!.x + 0.02 * cos(a), y: p.last!.y + 0.02 * sin(a))) }
    if ShapeRecognizer.recognize(p) != nil { wrong += 1 }
}
print("  scribbles read as a shape: \(wrong)/500")
expect(wrong <= 25, "scribbles mostly do nothing")
expect(ShapeRecognizer.recognize(line([(0, 0), (0, 1), (1, 0), (1, 1)], shake: 0.002)) == nil, "an N is not a Z")
expect(ShapeRecognizer.recognize(line([(0, 0), (1, 1)], shake: 0.001)) == nil, "a diagonal is no swipe")

print(failures == 0 ? "OK: \(checks) checks" : "\(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
