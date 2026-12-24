import Foundation

struct Strategy: Equatable {
    let id: String
    let name: String
}

var failures = 0
var passed = 0
func check(_ ok: Bool, _ message: String, line: Int = #line) {
    if ok { passed += 1 } else { failures += 1; print("FAIL (line \(line)): \(message)") }
}

/// Answers with A records for a query, names as a pointer to the question.
func answer(_ query: [UInt8], _ ips: [String], rcode: UInt8 = 0) -> [UInt8] {
    var r = DNSWire.empty(query)!
    r[3] = (r[3] & 0xF0) | rcode
    r[7] = UInt8(ips.count)
    for ip in ips {
        r += [0xC0, 0x0C, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4]
        r += ip.split(separator: ".").map { UInt8($0)! }
    }
    return r
}

func rcode(_ r: [UInt8]) -> UInt8 { r[3] & 0x0F }
func ancount(_ r: [UInt8]) -> Int { Int(r[6]) << 8 | Int(r[7]) }

final class Fake: @unchecked Sendable {
    let lock = NSLock()
    var records: [String: [String]] = [:]
    var live: [String: Set<String>] = [:]   // sni -> addresses that complete TLS
    var probes: [String] = []
    var lookups = 0
    var now = Date(timeIntervalSince1970: 1_000_000)
    var engineActive = true
    var failFirst: Set<String> = []

    func router() -> YoutubeDNSRouter {
        YoutubeDNSRouter(
            lookupA: { host in
                self.lock.lock(); defer { self.lock.unlock() }
                self.lookups += 1
                return self.records[host] ?? []
            },
            probe: { ip, sni in
                self.lock.lock(); defer { self.lock.unlock() }
                let key = "\(sni)@\(ip)"
                self.probes.append(key)
                if self.failFirst.remove(key) != nil { return false }
                return self.live[sni]?.contains(ip) ?? false
            },
            clock: { self.lock.lock(); defer { self.lock.unlock() }; return self.now },
            isEngineActive: { self.lock.lock(); defer { self.lock.unlock() }; return self.engineActive })
    }

    func advance(_ seconds: TimeInterval) { lock.lock(); now.addTimeInterval(seconds); lock.unlock() }
    func probeCount() -> Int { lock.lock(); defer { lock.unlock() }; return probes.count }
}

let finished = DispatchSemaphore(value: 0)
Task {
        // domain matching
        for h in ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be", "youtubei.googleapis.com", "yt3.ggpht.com", "WWW.YouTube.com", "www.youtube.com."] {
            check(YoutubeDNSRouter.classify(h) == .frontend, "frontend \(h)")
        }
        for h in ["rr1---sn-a5mekn7r.googlevideo.com", "rr12---sn-4g5ednld.googlevideo.com", "RR3---SN-ABC.googlevideo.com"] {
            check(YoutubeDNSRouter.classify(h) == .ggc, "ggc \(h)")
        }
        for h in ["redirector.googlevideo.com", "rr---sn-x.googlevideo.com", "r1---sn-x.googlevideo.com", "rr1---sn-x.googlevideo.com.example.org",
                  "i.ytimg.com", "www.gstatic.com", "discord.com", "google.com", "studio.youtube.com", "googlevideo.com"] {
            check(YoutubeDNSRouter.classify(h) == .none, "unrelated \(h)")
        }

        // wire format
        let q = DNSWire.buildQuery("www.youtube.com", type: 1, id: 0xBEEF)
        let a = DNSWire.answerA(q, ip: "203.0.113.20", ttl: 60)!
        check(a[0] == 0xBE && a[1] == 0xEF, "answer keeps id")
        check(rcode(a) == 0 && ancount(a) == 1, "answer header")
        check(DNSWire.aRecords(a) == ["203.0.113.20"], "answer parses back")
        check(DNSWire.aRecords(answer(q, ["203.0.113.1", "203.0.113.2"])) == ["203.0.113.1", "203.0.113.2"], "two records")
        let nx = DNSWire.nxdomain(q)!
        check(rcode(nx) == 3 && ancount(nx) == 0 && nx[0] == 0xBE, "nxdomain")
        let empty = DNSWire.empty(q)!
        check(rcode(empty) == 0 && ancount(empty) == 0, "empty noerror")
        check(nx.count == EncryptedDNS.questionEnd(q), "nxdomain is question only")

        // upstream YouTube address fails, a gstatic address works: override
        do {
            let f = Fake()
            f.records = ["www.youtube.com": ["203.0.113.10"], "i.ytimg.com": ["203.0.113.20"], "www.gstatic.com": ["203.0.113.21"]]
            f.live = ["www.youtube.com": ["203.0.113.20", "203.0.113.21"]]
            let r = f.router()
            let up = answer(q, ["203.0.113.10"])
            let d = await r.decide(name: "www.youtube.com", type: 1, upstream: up)
            check(d == YoutubeDNSDecision(action: .address, address: "203.0.113.20"), "override to live GFE: \(d)")
            let out = YoutubeDNSRouter.apply(d, query: q, upstream: up)
            check(DNSWire.aRecords(out) == ["203.0.113.20"], "A answer rewritten")

            let q6 = DNSWire.buildQuery("m.youtube.com", type: 28)
            let d6 = await r.decide(name: "m.youtube.com", type: 28, upstream: DNSWire.empty(q6)!)
            check(d6.action == .empty, "AAAA empty while override active: \(d6)")
            let qh = DNSWire.buildQuery("youtu.be", type: 65)
            let dh = await r.decide(name: "youtu.be", type: 65, upstream: DNSWire.empty(qh)!)
            check(dh.action == .empty, "HTTPS empty while override active")
            let before = f.probeCount()
            _ = await r.decide(name: "music.youtube.com", type: 1, upstream: up)
            check(f.probeCount() == before, "cached pick, no new probes")
            f.advance(13 * 60)
            _ = await r.decide(name: "music.youtube.com", type: 1, upstream: up)
            check(f.probeCount() > before, "re-probes after TTL")
        }

        // upstream works: no override, AAAA untouched
        do {
            let f = Fake()
            f.records = ["www.youtube.com": ["203.0.113.10"], "i.ytimg.com": ["203.0.113.20"], "www.gstatic.com": []]
            f.live = ["www.youtube.com": ["203.0.113.10", "203.0.113.20"]]
            let r = f.router()
            let up = answer(q, ["203.0.113.10"])
            let d = await r.decide(name: "www.youtube.com", type: 1, upstream: up)
            check(d.action == .pass, "upstream works, pass: \(d)")
            check(YoutubeDNSRouter.apply(d, query: q, upstream: up) == up, "upstream answer unchanged")
            let d6 = await r.decide(name: "www.youtube.com", type: 28, upstream: up)
            check(d6.action == .pass, "AAAA passes without override")
        }

        // nothing works (offline): fall back to upstream
        do {
            let f = Fake()
            f.records = ["www.youtube.com": ["203.0.113.10"], "i.ytimg.com": ["203.0.113.20"], "www.gstatic.com": ["203.0.113.21"]]
            let r = f.router()
            let d = await r.decide(name: "www.youtube.com", type: 1, upstream: answer(q, ["203.0.113.10"]))
            check(d.action == .pass, "no live candidate, pass: \(d)")
            let d6 = await r.decide(name: "www.youtube.com", type: 28, upstream: answer(q, []))
            check(d6.action == .pass, "AAAA passes when nothing works")
        }

        // unrelated names pass without probes
        do {
            let f = Fake()
            let r = f.router()
            let qi = DNSWire.buildQuery("i.ytimg.com", type: 1)
            let d = await r.decide(name: "i.ytimg.com", type: 1, upstream: answer(qi, ["203.0.113.20"]))
            check(d.action == .pass && f.probeCount() == 0, "unrelated passes")
        }

        // dead GGC node: NXDOMAIN for A and AAAA, cached; live node passes
        do {
            let f = Fake()
            let r = f.router()
            let dead = "rr1---sn-dead.googlevideo.com"
            let qd = DNSWire.buildQuery(dead, type: 1)
            f.records["www.gstatic.com"] = ["203.0.113.99"]
            f.live = [dead: [], "rr2---sn-live.googlevideo.com": ["203.0.113.30"], "www.gstatic.com": ["203.0.113.99"]]
            let d = await r.decide(name: dead, type: 1, upstream: answer(qd, ["203.0.113.40"]))
            check(d.action == .nxdomain, "dead node NXDOMAIN: \(d)")
            let out = YoutubeDNSRouter.apply(d, query: qd, upstream: answer(qd, ["203.0.113.40"]))
            check(rcode(out) == 3, "NXDOMAIN wire")
            let probes = f.probeCount()
            let d6 = await r.decide(name: dead, type: 28, upstream: DNSWire.empty(qd)!)
            check(d6.action == .nxdomain, "AAAA of dead node NXDOMAIN")
            _ = await r.decide(name: dead, type: 1, upstream: answer(qd, ["203.0.113.40"]))
            check(f.probeCount() == probes, "dead node cached")
            f.advance(6 * 60)
            f.live[dead] = ["203.0.113.40"]
            let again = await r.decide(name: dead, type: 1, upstream: answer(qd, ["203.0.113.40"]))
            check(again.action == .pass && f.probeCount() > probes, "node rechecked after TTL and alive")

            let live = "rr2---sn-live.googlevideo.com"
            let ql = DNSWire.buildQuery(live, type: 1)
            let dl = await r.decide(name: live, type: 1, upstream: answer(ql, ["203.0.113.30"]))
            check(dl.action == .pass, "live node passes")
            let dl6 = await r.decide(name: live, type: 28, upstream: DNSWire.empty(ql)!)
            check(dl6.action == .pass, "AAAA of live node passes")

            // unknown node asked over AAAA only: no check, pass
            let du = await r.decide(name: "rr9---sn-unknown.googlevideo.com", type: 28, upstream: DNSWire.empty(ql)!)
            check(du.action == .pass, "unknown AAAA passes")
        }

        // safety valve: more than 8 dead nodes in a row pauses suppression; a live node resets it
        do {
            let f = Fake()
            f.records["www.gstatic.com"] = ["203.0.113.99"]
            f.live["www.gstatic.com"] = ["203.0.113.99"]
            let r = f.router()
            var actions: [YoutubeDNSAction] = []
            for i in 1...10 {
                let h = "rr\(i)---sn-bad\(i).googlevideo.com"
                let qh = DNSWire.buildQuery(h, type: 1)
                actions.append(await r.decide(name: h, type: 1, upstream: answer(qh, ["203.0.113.\(50 + i)"])).action)
            }
            check(actions[0..<8].allSatisfy { $0 == .nxdomain }, "first 8 dead nodes suppressed: \(actions)")
            check(actions[8] == .pass && actions[9] == .pass, "after 8 in a row suppression pauses: \(actions)")
            let cachedDead = await r.decide(name: "rr1---sn-bad1.googlevideo.com", type: 1, upstream: answer(q, ["203.0.113.51"]))
            check(cachedDead.action == .pass, "cached dead node passes during pause")

            f.advance(11 * 60)
            let h = "rr1---sn-bad1.googlevideo.com"
            let after = await r.decide(name: h, type: 1, upstream: answer(DNSWire.buildQuery(h, type: 1), ["203.0.113.51"]))
            check(after.action == .nxdomain, "suppression resumes after the pause: \(after)")
        }

        // false-dead protection: engine off, control host unreachable, single retry, and resetCache
        do {
            let f = Fake()
            f.records["www.gstatic.com"] = ["203.0.113.99"]
            f.live["www.gstatic.com"] = ["203.0.113.99"]
            f.engineActive = false
            let r = f.router()
            let host = "rr5---sn-off.googlevideo.com"
            let qh = DNSWire.buildQuery(host, type: 1)
            let dOff = await r.decide(name: host, type: 1, upstream: answer(qh, ["203.0.113.70"]))
            check(dOff.action == .pass && f.probeCount() == 0, "engine off skips GGC suppression")

            // network blip: control host unreachable does not suppress or poison cache
            f.engineActive = true
            f.live["www.gstatic.com"] = []
            let dBlip = await r.decide(name: host, type: 1, upstream: answer(qh, ["203.0.113.70"]))
            check(dBlip.action == .pass, "control host unreachable passes through")
            // now control host recovers: node was not cached, so it is probed and suppressed
            f.live["www.gstatic.com"] = ["203.0.113.99"]
            let dDead = await r.decide(name: host, type: 1, upstream: answer(qh, ["203.0.113.70"]))
            check(dDead.action == .nxdomain, "node suppressed once control host is up")

            // resetCache clears cached dead verdict immediately
            f.live[host] = ["203.0.113.70"]
            r.resetCache()
            let dReset = await r.decide(name: host, type: 1, upstream: answer(qh, ["203.0.113.70"]))
            check(dReset.action == .pass, "resetCache re-probes immediately")

            // single retry saves a transiently failing node
            let flaky = "rr6---sn-flaky.googlevideo.com"
            let qf = DNSWire.buildQuery(flaky, type: 1)
            f.live[flaky] = ["203.0.113.71"]
            f.failFirst.insert("\(flaky)@203.0.113.71")
            let dRetry = await r.decide(name: flaky, type: 1, upstream: answer(qf, ["203.0.113.71"]))
            check(dRetry.action == .pass, "single retry saves transiently failing node")
        }

        print("youtube dns: \(passed) passed, \(failures) failed")
        finished.signal()
        exit(failures == 0 ? 0 : 1)
}
finished.wait()
