import Foundation

enum YoutubeDNSKind { case none, frontend, ggc }

enum YoutubeDNSAction { case pass, address, empty, nxdomain }

struct YoutubeDNSDecision: Equatable {
    let action: YoutubeDNSAction
    let address: String?
    static let passThrough = YoutubeDNSDecision(action: .pass, address: nil)
}

/// YouTube routing inside the local encrypted DNS resolver.
/// Frontend domains: when the address DoH gives for www.youtube.com does not complete TLS with that name, but
/// another Google frontend address (from i.ytimg.com or www.gstatic.com) does, A answers point there and
/// AAAA/HTTPS answers come back empty so clients use that IPv4.
/// rrN---sn-*.googlevideo.com cache nodes: a node whose address does not complete TLS with its own name gets
/// NXDOMAIN, so the player moves on to another node. If many nodes in a row fail, suppression pauses.
final class YoutubeDNSRouter: @unchecked Sendable {
    static let typeA: UInt16 = 1
    static let typeAAAA: UInt16 = 28
    static let typeHTTPS: UInt16 = 65

    static let frontendHosts: Set<String> = [
        "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be",
        "youtubei.googleapis.com", "yt3.ggpht.com",
    ]
    /// Names whose A records are candidate frontend addresses.
    static let candidateHosts = ["www.youtube.com", "i.ytimg.com", "www.gstatic.com"]

    static let frontendTTL: TimeInterval = 12 * 60
    static let frontendRetryTTL: TimeInterval = 2 * 60
    static let ggcTTL: TimeInterval = 5 * 60
    static let bypassFor: TimeInterval = 10 * 60
    static let bypassAfterFailures = 8

    static let controlHost = "www.gstatic.com"

    private let lookupA: @Sendable (String) async -> [String]
    private let probe: @Sendable (String, String) async -> Bool
    private let clock: @Sendable () -> Date
    private let isEngineActive: @Sendable () -> Bool

    private let lock = NSLock()
    private var frontendRefreshing = false
    private var frontendWaiters: [CheckedContinuation<String?, Never>] = []
    private var frontendPick: String?
    private var frontendUntil = Date.distantPast
    private var ggc: [String: (dead: Bool, until: Date)] = [:]
    private var ggcWaiters: [String: [CheckedContinuation<Bool, Never>]] = [:]
    private var failedRun: Set<String> = []
    private var bypassUntil = Date.distantPast

    init(lookupA: @escaping @Sendable (String) async -> [String],
         probe: @escaping @Sendable (String, String) async -> Bool,
         clock: @escaping @Sendable () -> Date = { Date() },
         isEngineActive: @escaping @Sendable () -> Bool = { true }) {
        self.lookupA = lookupA
        self.probe = probe
        self.clock = clock
        self.isEngineActive = isEngineActive
    }

    /// Clears cached GGC dead-node and frontend verdicts (e.g. after wake or network change).
    func resetCache() {
        lock.lock()
        ggc.removeAll()
        failedRun.removeAll()
        bypassUntil = .distantPast
        frontendUntil = .distantPast
        lock.unlock()
    }

    static func classify(_ name: String) -> YoutubeDNSKind {
        var host = name.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        if frontendHosts.contains(host) { return .frontend }
        if host.range(of: "^rr[0-9]+---sn-.*\\.googlevideo\\.com$", options: .regularExpression) != nil { return .ggc }
        return .none
    }

    var frontendOverrideActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return frontendPick != nil && frontendUntil > clock()
    }

    /// Decides for a query and its upstream answer.
    func decide(name: String, type: UInt16, upstream: [UInt8]) async -> YoutubeDNSDecision {
        guard upstream.count >= 12 else { return .passThrough }
        var host = name.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        switch Self.classify(host) {
        case .frontend:
            guard type == Self.typeA || type == Self.typeAAAA || type == Self.typeHTTPS else { return .passThrough }
            guard let pick = await frontendPick(upstream: upstream, type: type) else { return .passThrough }
            return type == Self.typeA ? YoutubeDNSDecision(action: .address, address: pick) : YoutubeDNSDecision(action: .empty, address: nil)
        case .ggc:
            guard isEngineActive() else { return .passThrough }
            guard type == Self.typeA || type == Self.typeAAAA else { return .passThrough }
            return await ggcDead(host: host, type: type, upstream: upstream) ? YoutubeDNSDecision(action: .nxdomain, address: nil) : .passThrough
        case .none:
            return .passThrough
        }
    }

    /// The answer to send for a decision.
    static func apply(_ decision: YoutubeDNSDecision, query: [UInt8], upstream: [UInt8]) -> [UInt8] {
        switch decision.action {
        case .address:
            guard let ip = decision.address else { return upstream }
            return DNSWire.answerA(query, ip: ip, ttl: 60) ?? upstream
        case .empty: return DNSWire.empty(query) ?? upstream
        case .nxdomain: return DNSWire.nxdomain(query) ?? upstream
        case .pass: return upstream
        }
    }

    private func frontendPick(upstream: [UInt8], type: UInt16) async -> String? {
        lock.lock()
        if frontendUntil > clock() {
            let pick = frontendPick
            lock.unlock()
            return pick
        }
        if type != Self.typeA && !frontendRefreshing {
            let pick = frontendPick
            lock.unlock()
            return pick
        }
        let start = !frontendRefreshing
        frontendRefreshing = true
        lock.unlock()
        if start {
            let pick = await refreshFrontend(upstream: upstream)
            lock.lock()
            let waiters = frontendWaiters
            frontendWaiters.removeAll()
            frontendRefreshing = false
            lock.unlock()
            for w in waiters { w.resume(returning: pick) }
            return pick
        }
        return await withCheckedContinuation { c in
            lock.lock()
            if !frontendRefreshing {
                let pick = frontendPick
                lock.unlock()
                c.resume(returning: pick)
                return
            }
            frontendWaiters.append(c)
            lock.unlock()
        }
    }

    private func refreshFrontend(upstream: [UInt8]) async -> String? {
        var lists: [[String]] = []
        await withTaskGroup(of: (Int, [String]).self) { group in
            for (i, host) in Self.candidateHosts.enumerated() {
                group.addTask { (i, await self.lookupA(host)) }
            }
            var out = Array(repeating: [String](), count: Self.candidateHosts.count)
            for await (i, ips) in group { out[i] = ips }
            lists = out
        }
        func unique(_ xs: [String]) -> [String] {
            var seen = Set<String>()
            return xs.filter { seen.insert($0).inserted }
        }
        // only the addresses in this answer count as upstream; other www.youtube.com addresses are candidates too
        let youtube = unique(DNSWire.aRecords(upstream)).filter(DNSWire.isIPv4)
        let others = unique(lists[0] + lists[1] + lists[2]).filter { DNSWire.isIPv4($0) && !youtube.contains($0) }
        let candidates = Array(youtube.enumerated().map { $0.element }.filter { !DNSWire.isBogus($0) }.prefix(12))
            + others.filter { !DNSWire.isBogus($0) }
        let list = Array(candidates.prefix(12))
        var results = Array(repeating: false, count: list.count)
        await withTaskGroup(of: (Int, Bool).self) { group in
            for (i, ip) in list.enumerated() {
                group.addTask { (i, await self.probe(ip, "www.youtube.com")) }
            }
            for await (i, ok) in group { results[i] = ok }
        }
        let upstreamOK = youtube.contains { ip in
            guard let i = list.firstIndex(of: ip) else { return false }
            return results[i]
        }
        var pick: String?
        if !upstreamOK, let i = results.firstIndex(of: true) { pick = list[i] }
        let ttl = (!list.isEmpty && results.contains(true)) ? Self.frontendTTL : Self.frontendRetryTTL
        lock.lock()
        frontendPick = pick
        frontendUntil = clock().addingTimeInterval(ttl)
        lock.unlock()
        return pick
    }

    private func ggcDead(host: String, type: UInt16, upstream: [UInt8]) async -> Bool {
        lock.lock()
        let now = clock()
        if let cached = ggc[host], cached.until > now {
            let dead = cached.dead && bypassUntil <= now
            lock.unlock()
            return dead
        }
        if type != Self.typeA {
            lock.unlock()
            return false
        }
        let addresses = DNSWire.aRecords(upstream)
        if addresses.isEmpty {
            lock.unlock()
            return false
        }
        if ggcWaiters[host] != nil {
            lock.unlock()
            let dead = await withCheckedContinuation { c in
                lock.lock()
                if ggcWaiters[host] != nil {
                    ggcWaiters[host]!.append(c)
                    lock.unlock()
                } else {
                    let dead = ggc[host]?.dead ?? false
                    lock.unlock()
                    c.resume(returning: dead)
                }
            }
            lock.lock()
            let suppress = dead && bypassUntil <= clock()
            lock.unlock()
            return suppress
        }
        ggcWaiters[host] = []
        lock.unlock()

        let ips = Array(addresses.prefix(3))
        var alive = await probeAny(ips, sni: host)
        if !alive {
            // Retry once before concluding the node is dead.
            alive = await probeAny(ips, sni: host)
        }
        if !alive {
            // Verify general connectivity against a control host so a brief network blip does not poison the cache.
            let controlUp = await probeControl()
            if !controlUp {
                lock.lock()
                let waiters = ggcWaiters.removeValue(forKey: host) ?? []
                lock.unlock()
                for w in waiters { w.resume(returning: false) }
                return false
            }
        }
        let dead = !alive
        lock.lock()
        let t = clock()
        if ggc.count > 500 { ggc.removeAll() }
        ggc[host] = (dead, t.addingTimeInterval(Self.ggcTTL))
        let waiters = ggcWaiters.removeValue(forKey: host) ?? []
        if !dead {
            failedRun.removeAll()
            bypassUntil = .distantPast
        } else if bypassUntil <= t {
            failedRun.insert(host)
            if failedRun.count > Self.bypassAfterFailures {
                bypassUntil = t.addingTimeInterval(Self.bypassFor)
                failedRun.removeAll()
            }
        }
        let suppress = dead && bypassUntil <= t
        lock.unlock()
        for w in waiters { w.resume(returning: dead) }
        return suppress
    }

    private func probeAny(_ ips: [String], sni: String) async -> Bool {
        var alive = false
        await withTaskGroup(of: Bool.self) { group in
            for ip in ips { group.addTask { await self.probe(ip, sni) } }
            for await ok in group {
                if ok { alive = true }
            }
        }
        return alive
    }

    private func probeControl() async -> Bool {
        let ips = (await lookupA(Self.controlHost)).filter { DNSWire.isIPv4($0) && !DNSWire.isBogus($0) }
        guard let first = ips.first else { return false }
        return await probe(first, Self.controlHost)
    }
}

/// Reading A records from answers and building small answers to a query.
enum DNSWire {
    static func aRecords(_ m: [UInt8]) -> [String] {
        guard m.count >= 12 else { return [] }
        let questions = Int(EncryptedDNS.be16(m, 4))
        let answers = Int(EncryptedDNS.be16(m, 6))
        var pos = 12
        for _ in 0..<questions {
            guard let next = skipName(m, pos) else { return [] }
            pos = next + 4
        }
        var out: [String] = []
        for _ in 0..<answers {
            guard let next = skipName(m, pos), next + 10 <= m.count else { return out }
            let type = EncryptedDNS.be16(m, next)
            let length = Int(EncryptedDNS.be16(m, next + 8))
            pos = next + 10
            guard pos + length <= m.count else { return out }
            if type == 1 && length == 4 {
                out.append("\(m[pos]).\(m[pos + 1]).\(m[pos + 2]).\(m[pos + 3])")
            }
            pos += length
        }
        return out
    }

    private static func skipName(_ m: [UInt8], _ start: Int) -> Int? {
        var pos = start
        while pos < m.count {
            let len = Int(m[pos])
            if len == 0 { return pos + 1 }
            if len & 0xC0 == 0xC0 { return pos + 2 <= m.count ? pos + 2 : nil }
            pos += len + 1
        }
        return nil
    }

    static func isIPv4(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { !$0.isEmpty && $0.count <= 3 && $0.allSatisfy(\.isNumber) && (Int($0) ?? 256) <= 255 }
    }

    /// Addresses a block page or a dead end often uses.
    static func isBogus(_ s: String) -> Bool {
        let b = s.split(separator: ".").compactMap { Int($0) }
        guard b.count == 4 else { return true }
        return b[0] == 10 || b[0] == 127 || b[0] == 0 || (b[0] == 192 && b[1] == 168) || (b[0] == 172 && b[1] >= 16 && b[1] <= 31)
    }

    static func buildQuery(_ name: String, type: UInt16, id: UInt16 = 0x1234) -> [UInt8] {
        var q: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF), 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]
        for label in name.split(separator: ".") {
            let raw = Array(label.utf8)
            q.append(UInt8(raw.count))
            q += raw
        }
        q.append(0)
        q += [UInt8(type >> 8), UInt8(type & 0xFF), 0, 1]
        return q
    }

    /// The question of the query as a response with the given rcode and answer count.
    private static func header(_ query: [UInt8], rcode: UInt16, answers: UInt16) -> [UInt8]? {
        guard query.count >= 12, EncryptedDNS.questionEnd(query) > 0 else { return nil }
        var r = EncryptedDNS.servFail(query)
        let rd = EncryptedDNS.be16(query, 2) & 0x0100
        EncryptedDNS.put16(&r, 2, 0x8000 | rd | 0x0080 | rcode)
        EncryptedDNS.put16(&r, 6, answers)
        r[0] = query[0]
        r[1] = query[1]
        return r
    }

    static func answerA(_ query: [UInt8], ip: String, ttl: UInt32) -> [UInt8]? {
        let parts = ip.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4, var r = header(query, rcode: 0, answers: 1) else { return nil }
        r += [0xC0, 0x0C, 0, 1, 0, 1]
        r += [UInt8(ttl >> 24), UInt8((ttl >> 16) & 0xFF), UInt8((ttl >> 8) & 0xFF), UInt8(ttl & 0xFF)]
        r += [0, 4]
        r += parts
        return r
    }

    static func empty(_ query: [UInt8]) -> [UInt8]? { header(query, rcode: 0, answers: 0) }

    static func nxdomain(_ query: [UInt8]) -> [UInt8]? { header(query, rcode: 3, answers: 0) }
}
