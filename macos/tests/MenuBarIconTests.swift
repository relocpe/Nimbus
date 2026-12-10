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
eq(ConnectingMotion.frameCount, 20, "launch frames")
near(ConnectingMotion.cycle, 20.0 / 12, "launch cycle")
eq(ConnectingMotion.index(at: step), 1, "second frame")
eq(ConnectingMotion.index(at: 19 * step + 0.01), 19, "last frame")
eq(ConnectingMotion.index(at: 20 * step), 0, "loops")

var p = MarkPlayer()
eq(p.frame(at: 0), .off, "starts off")
near(p.nextTick(at: 0), nil, "no timer while off")

// off -> launch: the entry move, then the loop
p.set(.checking, now: 10)
eq(p.frame(at: 10), .transition(.enter, 0), "entry first frame")
eq(p.frame(at: 10 + 4 * step + 0.01), .transition(.enter, 4), "entry last frame")
near(p.nextTick(at: 10.01), step - 0.01, "tick on the next frame boundary")
let loopStart = 10 + MarkTransition.enter.duration
eq(p.frame(at: loopStart + 0.001), .connecting(0), "loop starts after the entry")
eq(p.frame(at: loopStart + 3 * step + 0.01), .connecting(3), "loop runs")
eq(p.frame(at: loopStart + 19.99), .connecting(ConnectingMotion.index(at: 19.99)), "still running before 20 s")
eq(p.frame(at: loopStart + 20), .connectingStill, "still frame at 20 s")
near(p.nextTick(at: loopStart + 20.5), nil, "no timer after the limit")
p.restartChecking(now: 40)
eq(p.frame(at: 40 + 2 * step + 0.01), .connecting(2), "user restart starts a new limit")

// launch -> on
p.set(.on, now: 50)
eq(p.frame(at: 50), .transition(.connect, 0), "connect move")
eq(p.frame(at: 50 + MarkTransition.connect.duration), .on, "then on")
near(p.nextTick(at: 50 + MarkTransition.connect.duration + 1), nil, "no timer while on")

// on -> fail
p.set(.problem, now: 60)
eq(p.frame(at: 60.01), .transition(.fault, 0), "fault move")
eq(p.frame(at: 61), .fail, "then fail")
near(p.nextTick(at: 61), nil, "no timer on fail")

// fail -> off: at once
p.set(.off, now: 70)
eq(p.frame(at: 70), .off, "fail to off at once")

// off -> on, on -> off
p.set(.on, now: 80)
eq(p.frame(at: 80), .transition(.switchOn, 0), "switch on")
eq(p.frame(at: 80 + 6 * step + 0.01), .transition(.switchOn, 6), "switch on last frame")
eq(p.frame(at: 81), .on, "on")
p.set(.off, now: 90)
eq(p.frame(at: 90.01), .transition(.switchOff, 0), "switch off")
eq(p.frame(at: 91), .off, "off")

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
    eq(r.frame(at: 2), .connectingStill, "pause \(field): no entry move, still launch pose")
    near(r.nextTick(at: 2.3), nil, "pause \(field): no timer")
    r.set(.on, now: 3)
    eq(r.frame(at: 3), .on, "pause \(field): on at once")
}
eq(MarkPauses().still, false, "no pause by default")

var resumed = MarkPlayer()
resumed.setPauses(MarkPauses(lowPower: true), now: 0)
resumed.set(.checking, now: 0)
eq(resumed.frame(at: 1), .connectingStill, "low power holds the still frame")
resumed.setPauses(MarkPauses(), now: 2)
eq(resumed.frame(at: 2), .connecting(ConnectingMotion.index(at: 2)), "resume within 20 s runs the loop again")

eq(MarkTransition.between(.problem, .checking), nil, "retry from fail goes straight to the loop")
eq(MarkFrame.on.assetName, "nimbus-menubar-on", "on asset")
eq(MarkFrame.off.darkAssetName, "nimbus-menubar-dark-off", "dark asset")
eq(MarkFrame.connecting(11).assetName, "nimbus-menubar-connecting-11", "loop frame")
eq(MarkFrame.transition(.switchOn, 6).assetName, "nimbus-menubar-switch-on-06", "transition frame")
eq(MarkFrame.connectingStill.assetName, "nimbus-menubar-connecting-static", "still")
eq(MarkFrame.all.count, 4 + 20 + 7 + 4 + 5 + 6 + 4, "frame count")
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
