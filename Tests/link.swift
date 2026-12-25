import Foundation

/// Plays the part of the app: a begin, a second of finger movement and an end, sent through the real bridge.
@main
struct LinkTest {
    static func main() {
        let link = VideoLink(port: ProcessInfo.processInfo.environment["KANTPAD_PORT"]!)
        var times: [Double] = []
        link.onStatus = { times.append($0.time) }
        link.start()
        func run(_ s: Double) { RunLoop.main.run(until: Date() + s) }
        let deadline = Date() + 20
        while !link.isConnected, Date() < deadline { run(0.1) }
        guard link.isConnected else { print("FAIL no bridge connected"); exit(1) }
        print("ok    bridge connected")
        run(1.5)
        link.begin()
        for _ in 0..<100 { link.move(by: 0.004); run(0.01) }
        link.end()
        run(0.5)
        guard let first = times.first, let last = times.last else { print("FAIL no status from the video"); exit(1) }
        print(String(format: "ok    %d status replies, %.1f s to %.1f s", times.count, first, last))
        print(abs(last - first - 24) < 0.6 ? "ok    moved 40% of a 60 s video" : "FAIL moved \(last - first) s")
        link.skip(seconds: -15)
        run(0.5)
        print(abs(times.last! - last + 15) < 2 ? "ok    skip back 15 s" : "FAIL skip gave \(times.last! - last)")
        exit(0)
    }
}
