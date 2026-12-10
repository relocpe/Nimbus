import Foundation

var failures = 0
func eq<T: Equatable>(_ a: T, _ b: T, _ message: String, line: Int = #line) {
    if a != b { failures += 1; print("FAIL (line \(line)): \(message): got \(a), expected \(b)") }
}
func near(_ a: TimeInterval?, _ b: TimeInterval?, _ message: String, line: Int = #line) {
    let ok = (a == nil && b == nil) || (a != nil && b != nil && abs(a! - b!) < 0.000_5)
    if !ok { failures += 1; print("FAIL (line \(line)): \(message): got \(String(describing: a)), expected \(String(describing: b))") }
}

let step = 1.0 / 12
let d = 0.001

eq(MarkSequence.switchOn.frames, 7, "switch-on frames")
near(MarkSequence.switchOn.duration, 7.0 / 12, "switch-on is 583 ms")
near(MarkSequence.checkingLoop.duration, 20.0 / 12, "loop 1.67 s")

// off → on: 7 stroke frames, then the pose, then no timer
var p = MarkPlayer()
p.set(.on, now: 0)
eq(p.frame(at: d), .sequence(.switchOn, 0), "stroke starts")
eq(p.frame(at: 6 * step + d), .sequence(.switchOn, 6), "last stroke frame")
eq(p.frame(at: 7 * step + d), .pose(.on), "then on")
near(p.nextTick(at: 2 * step + d), step - d, "ticks at 12 fps")
near(p.nextTick(at: 8 * step), nil, "no timer while on")

// click: one pixel lower for two frames, then the pose
p.click(now: 10)
eq(p.frame(at: 10 + d), .sequence(.clickOn, 0), "click frame")
eq(p.frame(at: 10 + 2 * step + d), .pose(.on), "click done")

// on → off
p.set(.off, now: 20)
eq(p.frame(at: 20 + 3 * step + d), .sequence(.switchOff, 3), "erase")
eq(p.frame(at: 20 + 4 * step + d), .pose(.off), "off")

// off → checking: entry, then the loop; 20 s later it plays on to frame 9 and stops on `check`
p.set(.checking, now: 30)
eq(p.frame(at: 30 + 4 * step + d), .sequence(.offToChecking, 4), "entry")
let loop = 30 + 5 * step
eq(p.frame(at: loop + d), .sequence(.checkingLoop, 0), "loop starts after the entry")
eq(p.frame(at: loop + 23 * step + d), .sequence(.checkingLoop, 3), "loop repeats")
eq(p.frame(at: loop + 19.99), .sequence(.checkingLoop, 19), "still looping before 20 s")
eq(p.frame(at: loop + 20 + d), .sequence(.checkingLoop, 0), "limit reached mid-cycle: plays on")
eq(p.frame(at: loop + 20 + 8 * step + d), .sequence(.checkingLoop, 8), "plays on")
eq(p.frame(at: loop + 20 + 9 * step + d), .pose(.check), "stops on check (frame 9)")
near(p.nextTick(at: loop + 21), nil, "no timer after the limit")
p.click(now: loop + 22)
eq(p.frame(at: loop + 22 + d), .pose(.check), "no click frames while checking")

p.restartChecking(now: 60)
eq(p.frame(at: 60 + 2 * step + d), .sequence(.checkingLoop, 2), "user restart starts a new limit")

// checking → on: one frame of check, then the gaps fill
p.set(.on, now: 70)
eq(p.frame(at: 70 + d), .pose(.check), "cut to check")
eq(p.frame(at: 70 + step + d), .sequence(.checkingToOn, 0), "fill")
eq(p.frame(at: 70 + 7 * step + d), .pose(.on), "on")

// fault and back
p.set(.problem, now: 80)
eq(p.frame(at: 80 + d), .sequence(.toFault, 0), "to fault")
eq(p.frame(at: 80 + 4 * step + d), .pose(.fault), "fault")
p.set(.checking, now: 90)
eq(p.frame(at: 90 + d), .sequence(.faultToChecking, 0), "retry")
eq(p.frame(at: 90 + 5 * step + d), .sequence(.checkingLoop, 0), "loop after retry")
p.set(.problem, now: 100)
p.set(.off, now: 101)
eq(p.frame(at: 101 + 2 * step + d), .sequence(.faultToOff, 2), "fault to off")
eq(p.frame(at: 101 + 3 * step + d), .pose(.off), "off after fault")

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
    eq(r.frame(at: 2), .pose(.check), "pause \(field): instant check pose")
    near(r.nextTick(at: 2.3), nil, "pause \(field): no timer")
    r.set(.on, now: 3)
    eq(r.frame(at: 3), .pose(.on), "pause \(field): on at once")
    r.click(now: 4)
    eq(r.frame(at: 4), .pose(.on), "pause \(field): no click frames")
}
eq(MarkPauses().still, false, "no pause by default")

var resumed = MarkPlayer()
resumed.setPauses(MarkPauses(lowPower: true), now: 0)
resumed.set(.checking, now: 0)
eq(resumed.frame(at: 1), .pose(.check), "low power holds the check pose")
resumed.setPauses(MarkPauses(), now: 2)
eq(resumed.frame(at: 2 + d), .sequence(.checkingLoop, 4), "resume within 20 s runs the loop again")
var late = MarkPlayer()
late.setPauses(MarkPauses(lowPower: true), now: 0)
late.set(.checking, now: 0)
late.setPauses(MarkPauses(), now: 25)
eq(late.frame(at: 25), .pose(.check), "resume after 20 s stays still")

eq(MarkFrame.pose(.on).assetName, "nimbus-menubar-on", "on asset")
eq(MarkFrame.pose(.off).darkAssetName, "nimbus-menubar-dark-off", "dark asset")
eq(MarkFrame.sequence(.checkingLoop, 11).assetName, "nimbus-menubar-checking-loop-11", "loop frame")
eq(MarkFrame.sequence(.switchOn, 6).assetName, "nimbus-menubar-switch-on-06", "transition frame")
eq(MarkFrame.all.count, 4 + 7 + 4 + 5 + 20 + 6 + 4 + 3 + 5 + 2 + 2 + 2, "frame count")
eq(Set(MarkFrame.all.map(\.assetName)).count, MarkFrame.all.count, "asset names unique")

let resources = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("macos/Resources")
if FileManager.default.fileExists(atPath: resources.path) {
    for frame in MarkFrame.all {
        for name in [frame.assetName, frame.darkAssetName] {
            for suffix in ["", "@2x"] {
                let file = resources.appendingPathComponent(name + suffix + ".png").path
                eq(FileManager.default.fileExists(atPath: file), true, "\(name)\(suffix).png exists")
            }
        }
    }
}

eq(MarkOverride(environment: [:]).state, nil, "no override in a normal launch")
eq(MarkOverride(environment: ["NIMBUS_SMOKE_MARK": "on", "NIMBUS_SMOKE_MOTION": "1"]).state, .on, "smoke state")
eq(MarkOverride(environment: ["NIMBUS_SMOKE_MOTION": "0"]).motion, false, "smoke still")

if failures > 0 {
    print("\(failures) failure(s)")
    exit(1)
}
print("menu bar icon tests passed")
