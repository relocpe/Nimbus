import Foundation

var failures = 0
func eq<T: Equatable>(_ a: T, _ b: T, _ message: String, line: Int = #line) {
    if a != b { failures += 1; print("FAIL (line \(line)): \(message): got \(a), expected \(b)") }
}
func near(_ a: TimeInterval?, _ b: TimeInterval?, _ message: String, line: Int = #line) {
    let ok = (a == nil && b == nil) || (a != nil && b != nil && abs(a! - b!) < 0.000_5)
    if !ok { failures += 1; print("FAIL (line \(line)): \(message): got \(String(describing: a)), expected \(String(describing: b))") }
}

eq(ConnectingMotion.frameCount, 12, "Челнок frames")
near(ConnectingMotion.cycle, 1.2, "Челнок cycle")
eq(ConnectingMotion.index(at: 0.1), 1, "Челнок second frame")
eq(ConnectingMotion.index(at: 1.15), 11, "Челнок last frame")
eq(ConnectingMotion.index(at: 1.2), 0, "Челнок loops")

var p = MarkPlayer()
eq(p.frame(at: 0), .off, "starts off")
near(p.nextTick(at: 0), nil, "no timer while off")

p.set(.checking, now: 10)
eq(p.frame(at: 10), .connecting(0), "Челнок first frame")
eq(p.frame(at: 10.11), .connecting(1), "Челнок second frame")
eq(p.frame(at: 11.15), .connecting(11), "Челнок last frame")
near(p.nextTick(at: 10.05), 0.05, "tick on the next frame boundary")
eq(p.frame(at: 29.99), .connecting(ConnectingMotion.index(at: 19.99)), "still running before 20 s")
eq(p.frame(at: 30), .connectingStill, "still frame at 20 s")
near(p.nextTick(at: 30.5), nil, "no timer after the limit")
p.restartChecking(now: 31)
eq(p.frame(at: 31.2), .connecting(2), "user restart starts a new limit")

p.set(.problem, now: 32)
eq(p.frame(at: 32), .fail, "fail at once")
near(p.nextTick(at: 32), nil, "no timer on fail")

p.set(.on, now: 40)
eq(p.frame(at: 40), .on, "on is one still frame")
eq(p.frame(at: 47), .on, "on does not animate")
near(p.nextTick(at: 40.5), nil, "no timer while on")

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
    r.setPauses(q, now: 1)
    r.set(.checking, now: 2)
    eq(r.frame(at: 2.3), .connectingStill, "pause \(field) keeps Челнок still")
    near(r.nextTick(at: 2.3), nil, "pause \(field) no Челнок timer")
    r.set(.on, now: 3)
    eq(r.frame(at: 3), .on, "pause \(field) on at once")
}
eq(paused.still, false, "no pause by default")

var resumed = MarkPlayer()
resumed.setPauses(MarkPauses(lowPower: true), now: 0)
resumed.set(.checking, now: 0)
eq(resumed.frame(at: 1), .connectingStill, "low power holds the still frame")
resumed.setPauses(MarkPauses(), now: 2)
eq(resumed.frame(at: 2), .connecting(ConnectingMotion.index(at: 2)), "resume within 20 s runs Челнок again")
paused.reduceMotion = true
resumed.setPauses(paused, now: 3)
eq(resumed.frame(at: 3), .connectingStill, "reduce motion still frame")

var f = MarkPlayer()
f.set(.checking, now: 0)
f.set(.on, now: 0.95)
eq(f.frame(at: 0.95), .connecting(9), "250 ms left: Челнок plays out")
eq(f.frame(at: 1.15), .connecting(11), "plays the last frame")
near(f.nextTick(at: 1.15), 0.05, "tick at the end of the cycle")
eq(f.frame(at: 1.2), .on, "then on")
near(f.nextTick(at: 1.2), nil, "then no timer")

var g = MarkPlayer()
g.set(.checking, now: 0)
g.set(.on, now: 0.8)
eq(g.frame(at: 0.8), .on, "400 ms left: on at once")

var h = MarkPlayer()
h.set(.checking, now: 0)
h.set(.on, now: 2.25)
eq(h.frame(at: 2.25), .connecting(10), "second cycle with 150 ms left plays out")
eq(h.frame(at: 2.4), .on, "on after the second cycle")

var k = MarkPlayer()
k.setPauses(MarkPauses(reduceMotion: true), now: 0)
k.set(.checking, now: 0)
k.set(.on, now: 0.95)
eq(k.frame(at: 0.95), .on, "reduce motion switches at once")

var l = MarkPlayer()
l.set(.checking, now: 0)
l.set(.on, now: 20.95)
eq(l.frame(at: 20.95), .on, "after the limit switches at once")

var m = MarkPlayer()
m.set(.checking, now: 0)
m.set(.problem, now: 1.1)
eq(m.frame(at: 1.1), .fail, "fail does not wait for the cycle")

near(ConnectingMotion.finishDelay(elapsed: 0.9), 0.3, "300 ms left plays out")
near(ConnectingMotion.finishDelay(elapsed: 0.89), nil, "310 ms left switches")

eq(MarkFrame.on.assetName, "nimbus-menubar-on", "on asset")
eq(MarkFrame.off.assetName, "nimbus-menubar-off", "off asset")
eq(MarkFrame.fail.assetName, "nimbus-menubar-fail", "fail asset")
eq(MarkFrame.connecting(11).assetName, "nimbus-menubar-connecting-11", "Челнок frame")
eq(MarkFrame.connectingStill.assetName, "nimbus-menubar-connecting-static", "Челнок still")
eq(MarkFrame.all.count, 4 + 12, "frame count")
eq(Set(MarkFrame.all.map(\.assetName)).count, MarkFrame.all.count, "asset names unique")

let resources = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("macos/Resources")
if FileManager.default.fileExists(atPath: resources.path) {
    for frame in MarkFrame.all {
        for suffix in ["", "@2x"] {
            let file = resources.appendingPathComponent(frame.assetName + suffix + ".png").path
            eq(FileManager.default.fileExists(atPath: file), true, "\(frame.assetName)\(suffix).png exists")
        }
    }
}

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
near(DotMark.segmentStart(phase: 0), 0, "segment starts at the top of the diagonal")
near(DotMark.segmentStart(phase: 0.5), 1 - DotMark.segmentLength, "segment reaches the bottom halfway")
near(DotMark.segmentStart(phase: 1), 0, "segment comes back")
eq(DotMark.cells(for: .checking, segment: 0) == DotMark.cells(for: .checking, segment: 0.6), false, "segment travels")
for phase in stride(from: 0.0, through: 1.0, by: 0.05) {
    let lit = DotMark.cells(for: .checking, segment: DotMark.segmentStart(phase: phase)).filter { $0 == .accent }.count
    eq(lit > 0, true, "segment visible at \(phase)")
}

// Panel mark: one sweep when the panel opens, then a still picture.
eq(DotMark.sweepStart(at: 0, state: .off) == nil, true, "off doesn't sweep")
eq(DotMark.sweepStart(at: DotMark.sweepDuration, state: .on) == nil, true, "sweep ends")
eq(DotMark.sweepStart(at: DotMark.sweepDuration + 5, state: .checking) == nil, true, "no sweep later")
near(DotMark.sweepStart(at: DotMark.sweepDuration - 0.000_1, state: .checking).map { ($0 * 100).rounded() / 100 }, DotMark.segmentStill, "checking sweep settles on the still frame")
eq(DotMark.sweepCells(for: .on, start: 0.4).contains(.accent), true, "on: sweep lights the diagonal")
eq(DotMark.sweepCells(for: .on, start: 0.4).filter { $0 == .accent }.count <= 10, true, "sweep is a short segment")
eq(DotMark.sweepCells(for: .on, start: 1.0).contains(.accent), false, "on: sweep has left the mark")
eq(DotMark.sweepCells(for: .problem, start: -DotMark.segmentLength - 0.01).contains(.accent), false, "sweep starts off the mark")

print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
