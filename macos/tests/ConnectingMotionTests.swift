import Foundation

var failures = 0
func eq<T: Equatable>(_ a: T, _ b: T, _ message: String, line: Int = #line) {
    if a != b { failures += 1; print("FAIL (line \(line)): \(message): got \(a), expected \(b)") }
}

let m = ConnectingMotion.self
eq(m.frame(for: .checking, elapsed: 0, reduceMotion: false), .connecting(0), "first frame")
eq(m.frame(for: .checking, elapsed: 0.074, reduceMotion: false), .connecting(0), "still first frame")
eq(m.frame(for: .checking, elapsed: 0.075, reduceMotion: false), .connecting(1), "second frame")
eq(m.frame(for: .checking, elapsed: 1.125, reduceMotion: false), .connecting(15), "last frame")
eq(m.frame(for: .checking, elapsed: 1.2, reduceMotion: false), .connecting(0), "loop")
eq(m.frame(for: .checking, elapsed: 19.99, reduceMotion: false), .connecting(m.index(at: 19.99)), "before the limit")
eq(m.frame(for: .checking, elapsed: 20, reduceMotion: false), .still(.checking), "limit")
eq(m.frame(for: .checking, elapsed: 600, reduceMotion: false), .still(.checking), "after the limit")
eq(m.frame(for: .checking, elapsed: 1, reduceMotion: true), .still(.checking), "reduce motion")
eq(m.frame(for: .checking, elapsed: 1, reduceMotion: false, paused: true), .still(.checking), "paused")
eq(m.frame(for: .problem, elapsed: 1, reduceMotion: false), .still(.problem), "fail")
eq(m.frame(for: .on, elapsed: 1, reduceMotion: false), .still(.on), "on")
eq(m.frame(for: .off, elapsed: 1, reduceMotion: false), .still(.off), "off")
eq(m.animates(.checking, elapsed: 5, reduceMotion: false), true, "animates")
eq(m.animates(.checking, elapsed: 21, reduceMotion: false), false, "stops after the limit")
eq(m.animates(.problem, elapsed: 5, reduceMotion: false), false, "no timer on fail")

func near(_ a: TimeInterval?, _ b: TimeInterval?, _ message: String, line: Int = #line) {
    let ok = (a == nil && b == nil) || (a != nil && b != nil && abs(a! - b!) < 0.000_5)
    if !ok { failures += 1; print("FAIL (line \(line)): \(message): got \(String(describing: a)), expected \(String(describing: b))") }
}
eq(m.cycle, 1.2, "cycle")
near(m.finishDelay(elapsed: 0.9, reduceMotion: false), 0.3, "300 ms left plays out")
near(m.finishDelay(elapsed: 1.1, reduceMotion: false), 0.1, "100 ms left plays out")
near(m.finishDelay(elapsed: 2.3, reduceMotion: false), 0.1, "second cycle")
near(m.finishDelay(elapsed: 0.85, reduceMotion: false), nil, "350 ms left switches at once")
near(m.finishDelay(elapsed: 0.2, reduceMotion: false), nil, "early in the cycle switches at once")
near(m.finishDelay(elapsed: 1.2, reduceMotion: false), nil, "cycle start switches at once")
near(m.finishDelay(elapsed: 1.0, reduceMotion: true), nil, "reduce motion switches at once")
near(m.finishDelay(elapsed: 20.1, reduceMotion: false), nil, "after the limit switches at once")

eq(MarkFrame.still(.checking).assetName, "nimbus-connecting-static", "static asset")
eq(MarkFrame.connecting(3).assetName, "nimbus-connecting-03", "frame asset")
eq(MarkFrame.connecting(15).assetName, "nimbus-connecting-15", "last frame asset")
eq(StatusMark.assetName(for: .checking), "nimbus-connecting-static", "checking asset")
eq(Set(MarkFrame.allAssetNames).count, 20, "asset count")

print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
