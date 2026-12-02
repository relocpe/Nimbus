import Foundation

var failures = 0
func eq<T: Equatable>(_ a: T, _ b: T, _ message: String, line: Int = #line) {
    if a != b { failures += 1; print("FAIL (line \(line)): \(message): got \(a), expected \(b)") }
}
func near(_ a: TimeInterval?, _ b: TimeInterval?, _ message: String, line: Int = #line) {
    let ok = (a == nil && b == nil) || (a != nil && b != nil && abs(a! - b!) < 0.000_5)
    if !ok { failures += 1; print("FAIL (line \(line)): \(message): got \(String(describing: a)), expected \(String(describing: b))") }
}

eq(ConnectingMotion.frameCount, 7, "Челнок frames")
near(ConnectingMotion.cycle, 0.84, "Челнок cycle")
eq(Shimmer.frameCount, 24, "shimmer frames")
near(Shimmer.interval, 0.125, "shimmer at 8 fps")
eq(Shimmer.index(at: 0), 0, "shimmer start")
eq(Shimmer.index(at: 0.125), 1, "shimmer second frame")
eq(Shimmer.index(at: 2.875), 23, "shimmer last frame")
eq(Shimmer.index(at: 3), 0, "shimmer loops after 3 s")
eq(ConnectingMotion.index(at: 0.12), 1, "Челнок second frame")
eq(ConnectingMotion.index(at: 0.84), 0, "Челнок loops")

var p = MarkPlayer()
eq(p.frame(at: 0), .off, "starts off")
near(p.nextTick(at: 0), nil, "no timer while off")

p.set(.checking, now: 10)
eq(p.frame(at: 10), .connecting(0), "Челнок first frame")
eq(p.frame(at: 10.13), .connecting(1), "Челнок second frame")
eq(p.frame(at: 10.73), .connecting(6), "Челнок last frame")
near(p.nextTick(at: 10.05), 0.07, "tick on the next frame boundary")
eq(p.frame(at: 29.99), .connecting(ConnectingMotion.index(at: 19.99)), "still running before 20 s")
eq(p.frame(at: 30), .connectingStill, "still frame at 20 s")
near(p.nextTick(at: 30.5), nil, "no timer after the limit")
p.restartChecking(now: 31)
eq(p.frame(at: 31.2), .connecting(1), "user restart starts a new limit")

p.set(.problem, now: 32)
eq(p.frame(at: 32), .fail, "fail at once")
near(p.nextTick(at: 32), nil, "no timer on fail")

p.set(.on, now: 40)
eq(p.frame(at: 40), .on(0), "on starts the shimmer at frame 0")
eq(p.frame(at: 40.5), .on(4), "shimmer runs")
eq(p.frame(at: 43.1), .on(0), "shimmer loops")
near(p.nextTick(at: 40.5), 0.125, "shimmer tick")

var paused = MarkPauses()
for field in 0..<7 {
    var q = MarkPauses()
    switch field {
    case 0: q.screenAsleep = true
    case 1: q.systemAsleep = true
    case 2: q.sessionInactive = true
    case 3: q.screenLocked = true
    case 4: q.lowPower = true
    case 5: q.reduceMotion = true
    default: q.occluded = true
    }
    eq(q.still, true, "pause \(field) stops the icon")
    var r = MarkPlayer()
    r.set(.on, now: 0)
    r.setPauses(q, now: 1)
    eq(r.frame(at: 1.6), .on(0), "pause \(field) shows the still colored frame")
    near(r.nextTick(at: 1.6), nil, "pause \(field) cancels the timer")
    r.set(.checking, now: 2)
    eq(r.frame(at: 2.3), .connectingStill, "pause \(field) keeps Челнок still")
    near(r.nextTick(at: 2.3), nil, "pause \(field) no Челнок timer")
}
eq(paused.still, false, "no pause by default")

p.setPauses(MarkPauses(lowPower: true), now: 50)
eq(p.frame(at: 50.6), .on(0), "low power still frame")
p.setPauses(MarkPauses(), now: 52)
eq(p.frame(at: 52), .on(0), "resume starts from the still frame")
eq(p.frame(at: 52.25), .on(2), "resume runs on")
paused.reduceMotion = true
p.setPauses(paused, now: 53)
eq(p.frame(at: 53), .on(0), "reduce motion still frame")
p.setPauses(MarkPauses(), now: 54)

var f = MarkPlayer()
f.set(.checking, now: 0)
f.set(.on, now: 0.6)
eq(f.frame(at: 0.6), .connecting(5), "240 ms left: Челнок plays out")
eq(f.frame(at: 0.75), .connecting(6), "plays the last frame")
near(f.nextTick(at: 0.75), 0.09, "tick at the end of the cycle")
eq(f.frame(at: 0.84), .on(0), "then on")
eq(f.frame(at: 0.97), .on(1), "then the shimmer")

var g = MarkPlayer()
g.set(.checking, now: 0)
g.set(.on, now: 0.5)
eq(g.frame(at: 0.5), .on(0), "340 ms left: on at once")

var h = MarkPlayer()
h.set(.checking, now: 0)
h.set(.on, now: 1.5)
eq(h.frame(at: 1.5), .connecting(5), "second cycle with 180 ms left plays out")
eq(h.frame(at: 1.68), .on(0), "on after the second cycle")

var k = MarkPlayer()
k.setPauses(MarkPauses(reduceMotion: true), now: 0)
k.set(.checking, now: 0)
k.set(.on, now: 0.6)
eq(k.frame(at: 0.6), .on(0), "reduce motion switches at once")

var l = MarkPlayer()
l.set(.checking, now: 0)
l.set(.on, now: 20.7)
eq(l.frame(at: 20.7), .on(0), "after the limit switches at once")

var m = MarkPlayer()
m.set(.checking, now: 0)
m.set(.problem, now: 0.7)
eq(m.frame(at: 0.7), .fail, "fail does not wait for the cycle")

near(ConnectingMotion.finishDelay(elapsed: 0.54), 0.3, "300 ms left plays out")
near(ConnectingMotion.finishDelay(elapsed: 0.53), nil, "310 ms left switches")

eq(MarkFrame.off.isTemplate, true, "off is template")
eq(MarkFrame.fail.isTemplate, true, "fail is template")
eq(MarkFrame.connecting(3).isTemplate, true, "Челнок is template")
eq(MarkFrame.on(3).isTemplate, false, "on is colored")
eq(MarkFrame.on(3).assetName(tone: .dark), "nimbus-menubar-on-dark-03", "dark bar frame")
eq(MarkFrame.on(23).assetName(tone: .light), "nimbus-menubar-on-light-23", "light bar frame")
eq(MarkFrame.connecting(6).assetName(tone: .dark), "nimbus-menubar-connecting-06", "Челнок frame")
eq(MarkFrame.connectingStill.assetName(tone: .light), "nimbus-menubar-connecting-static", "Челнок still")
eq(MarkFrame.off.assetName(tone: .dark), MarkFrame.off.assetName(tone: .light), "template has one asset")
eq(MarkFrame.allAssetNames.count, 3 + 7 + 2 * 24, "asset count")
eq(Set(MarkFrame.allAssetNames).count, MarkFrame.allAssetNames.count, "asset names unique")

eq(MarkOverride(environment: [:]).state, nil, "no override in a normal launch")
eq(MarkOverride(environment: [:]).motion, nil, "no motion override in a normal launch")
eq(MarkOverride(environment: ["NIMBUS_SMOKE_MARK": "on", "NIMBUS_SMOKE_MOTION": "1"]).state, .on, "smoke state")
eq(MarkOverride(environment: ["NIMBUS_SMOKE_MOTION": "0"]).motion, false, "smoke still")

let dots = DotMark.cells(for: .on)
eq(dots.count, 12 * 14, "panel N size")
eq(dots.filter { $0 == .ink }.count, 80, "on: 56 stem dots and 24 diagonal dots")
eq(DotMark.cells(for: .off).contains(.ink), false, "off: only rings")
eq(DotMark.cells(for: .problem).contains(.gap), true, "problem: broken diagonal")
eq(DotMark.cells(for: .checking).filter { $0 == .accent }.isEmpty, false, "checking: red segment")

print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
