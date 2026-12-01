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

eq(m.framesToFinish(from: 0), 0, "full N at 0")
eq(m.framesToFinish(from: 13), 0, "full N at 13")
eq(m.framesToFinish(from: 15), 0, "full N at 15")
eq(m.framesToFinish(from: 9), 4, "300 ms left")
eq(m.framesToFinish(from: 12), 1, "75 ms left")
eq(m.framesToFinish(from: 8), 0, "375 ms left switches at once")
eq(m.framesToFinish(from: 2), 0, "early frame switches at once")

eq(MarkFrame.still(.checking).assetName, "nimbus-connecting-static", "static asset")
eq(MarkFrame.connecting(3).assetName, "nimbus-connecting-03", "frame asset")
eq(MarkFrame.connecting(15).assetName, "nimbus-connecting-15", "last frame asset")
eq(StatusMark.assetName(for: .checking), "nimbus-connecting-static", "checking asset")
eq(Set(MarkFrame.allAssetNames).count, 20, "asset count")

print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
