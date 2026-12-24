import CommonCrypto
import Foundation
import Security

// Logic shared with the Windows app (windows/src/Nimbus.Core), kept free of AppKit so the tests build it alone.

// MARK: - Telegram proxy (MTProto part ported from Flowseal/tg-ws-proxy, MIT)

enum TelegramProxy {
    static let defaultPort = 1443
    static let handshakeLength = 64
    static let abridged: UInt32 = 0xEFEF_EFEF
    static let intermediate: UInt32 = 0xEEEE_EEEE
    static let paddedIntermediate: UInt32 = 0xDDDD_DDDD

    /// Plain TCP addresses of the DCs, the last fallback.
    static let dcIPs: [Int: String] = [
        1: "149.154.175.50", 2: "149.154.167.51", 3: "149.154.175.100",
        4: "149.154.167.91", 5: "149.154.171.5", 203: "91.105.192.100",
    ]
    static let testDcIPs: [Int: String] = [1: "149.154.175.10", 2: "149.154.167.40", 3: "149.154.175.117"]
    /// DCs whose WebSocket front answers on a known address (the original's dc_redirects).
    static let wsTargets: [Int: String] = [2: "149.154.167.220", 4: "149.154.167.220"]
    static let wsPath = "/apiws"
    static let frontingSNI = "sprinthost.ru"

    /// Cloudflare proxy domains of the original, stored shifted there too.
    private static let cfEncoded = [
        "virkgj.com", "vmmzovy.com", "mkuosckvso.com", "zaewayzmplad.com", "twdmbzcm.com",
        "awzwsldi.com", "clngqrflngqin.com", "tjacxbqtj.com", "bxaxtxmrw.com", "dmohrsgmohcrwb.com",
        "vwbmtmoi.com", "khgrre.com", "ulihssf.com", "tmhqsdqmfpmk.com", "xwuwoqbm.com",
        "orgcnunpj.com", "zhkuldz.com", "zypoljnslxa.com", "efabnxaowuzs.com", "zaftuzsftqdq.com",
    ]
    static let cfDomains: [String] = cfEncoded.map(decodeCfDomain)

    static func decodeCfDomain(_ s: String) -> String {
        guard s.hasSuffix(".com") else { return s }
        let p = String(s.dropLast(4))
        func isLetter(_ u: Unicode.Scalar) -> Bool { (65...90).contains(u.value) || (97...122).contains(u.value) }
        let n = p.unicodeScalars.filter(isLetter).count
        var out = ""
        for u in p.unicodeScalars {
            guard isLetter(u) else { out.unicodeScalars.append(u); continue }
            let a = u.value >= 97 ? 97 : 65
            let v = ((Int(u.value) - a - n) % 26 + 26) % 26 + a
            if let scalar = Unicode.Scalar(UInt32(v)) { out.unicodeScalars.append(scalar) }
        }
        return out + ".co.uk"
    }

    static func wsDomains(dc: Int, media: Bool) -> [String] {
        let d = dc == 203 ? 2 : dc
        return media ? ["kws\(d)-1.web.telegram.org", "kws\(d).web.telegram.org"] : ["kws\(d).web.telegram.org"]
    }

    struct ClientInit {
        let dc: Int
        let media: Bool
        let testDC: Bool
        let proto: UInt32
        let prekeyAndIV: [UInt8]
        var dcIndex: Int16 { Int16(media ? -dc : dc) }
    }

    /// Reads the DC and protocol from the client's 64-byte init; nil for a wrong secret or protocol.
    /// secret nil: a plain obfuscated2 client (no MTProxy secret), as Telegram talks through SOCKS5.
    static func parseInit(_ handshake: [UInt8], secret: [UInt8]?) -> ClientInit? {
        guard handshake.count >= handshakeLength else { return nil }
        let prekeyAndIV = Array(handshake[8..<56])
        let key = clientKey(Array(prekeyAndIV[0..<32]), secret)
        guard let ctr = AesCtr(key: key, iv: Array(prekeyAndIV[32..<48])) else { return nil }
        let plain = ctr.transform(Array(handshake[0..<handshakeLength]))
        let proto = le32(plain, 56)
        guard proto == abridged || proto == intermediate || proto == paddedIntermediate else { return nil }
        let dcIdx = Int16(bitPattern: UInt16(plain[60]) | UInt16(plain[61]) << 8)
        var dc = abs(Int(dcIdx))
        let test = dc >= 10000
        if test { dc -= 10000 }
        return ClientInit(dc: dc, media: dcIdx < 0, testDC: test, proto: proto, prekeyAndIV: prekeyAndIV)
    }

    /// Our init towards Telegram: random bytes that avoid the reserved starts, with the tail encrypted.
    static func relayInit(proto: UInt32, dcIndex: Int16, random: (Int) -> [UInt8] = secureRandom) -> [UInt8] {
        let reserved: Set<UInt32> = [0x4845_4144, 0x504F_5354, 0x4745_5420, 0xEEEE_EEEE, 0xDDDD_DDDD, 0x1603_0102, 0x4F50_5449]
        var rnd: [UInt8]
        while true {
            rnd = random(handshakeLength)
            if rnd[0] == 0xEF { continue }
            if reserved.contains(be32(rnd, 0)) { continue }
            if rnd[4] == 0 && rnd[5] == 0 && rnd[6] == 0 && rnd[7] == 0 { continue }
            break
        }
        let stream = AesCtr(key: Array(rnd[8..<40]), iv: Array(rnd[40..<56]))?.transform(rnd) ?? rnd
        let d = UInt16(bitPattern: dcIndex)
        let extra = random(2)
        let tail: [UInt8] = [
            UInt8(proto & 0xFF), UInt8((proto >> 8) & 0xFF), UInt8((proto >> 16) & 0xFF), UInt8(proto >> 24),
            UInt8(d & 0xFF), UInt8(d >> 8), extra[0], extra[1],
        ]
        var result = rnd
        for i in 0..<8 { result[56 + i] = tail[i] ^ stream[56 + i] ^ rnd[56 + i] }
        return result
    }

    final class Ciphers {
        let clientDecrypt: AesCtr
        let clientEncrypt: AesCtr
        let telegramEncrypt: AesCtr
        let telegramDecrypt: AesCtr
        init(clientDecrypt: AesCtr, clientEncrypt: AesCtr, telegramEncrypt: AesCtr, telegramDecrypt: AesCtr) {
            self.clientDecrypt = clientDecrypt
            self.clientEncrypt = clientEncrypt
            self.telegramEncrypt = telegramEncrypt
            self.telegramDecrypt = telegramDecrypt
        }
    }

    static func clientKey(_ prekey: [UInt8], _ secret: [UInt8]?) -> [UInt8] {
        guard let secret else { return prekey }
        return sha256(prekey + secret)
    }

    static func buildCiphers(clientPrekeyAndIV: [UInt8], secret: [UInt8]?, relayInit: [UInt8]) -> Ciphers? {
        let reversed = Array(clientPrekeyAndIV.reversed())
        let relay = Array(relayInit[8..<56])
        let relayReversed = Array(relay.reversed())
        guard
            let clientDecrypt = AesCtr(key: clientKey(Array(clientPrekeyAndIV[0..<32]), secret), iv: Array(clientPrekeyAndIV[32..<48])),
            let clientEncrypt = AesCtr(key: clientKey(Array(reversed[0..<32]), secret), iv: Array(reversed[32..<48])),
            let telegramEncrypt = AesCtr(key: Array(relay[0..<32]), iv: Array(relay[32..<48])),
            let telegramDecrypt = AesCtr(key: Array(relayReversed[0..<32]), iv: Array(relayReversed[32..<48]))
        else { return nil }
        _ = clientDecrypt.transform([UInt8](repeating: 0, count: handshakeLength))
        _ = telegramEncrypt.transform([UInt8](repeating: 0, count: handshakeLength))
        return Ciphers(clientDecrypt: clientDecrypt, clientEncrypt: clientEncrypt, telegramEncrypt: telegramEncrypt, telegramDecrypt: telegramDecrypt)
    }

    static func newSecret() -> String { secureRandom(16).map { String(format: "%02x", $0) }.joined() }

    static func isValidSecret(_ s: String) -> Bool {
        s.count == 32 && s.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "0123456789abcdefABCDEF").contains($0) }
    }

    static func isValidPort(_ port: Int) -> Bool { (1024...65535).contains(port) }

    static func link(host: String = "127.0.0.1", port: Int, secret: String) -> String {
        "tg://proxy?server=\(host)&port=\(port)&secret=\(secret)"
    }

    static func secureRandom(_ count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return bytes
    }

    static func hexBytes(_ hex: String) -> [UInt8] {
        var out: [UInt8] = []
        var chars = Array(hex.utf8)
        if chars.count % 2 == 1 { chars.insert(UInt8(ascii: "0"), at: 0) }
        var i = 0
        while i + 1 < chars.count {
            out.append(UInt8(String(bytes: chars[i...i + 1], encoding: .ascii) ?? "00", radix: 16) ?? 0)
            i += 2
        }
        return out
    }

    static func le32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }

    static func be32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16 | UInt32(b[i + 2]) << 8 | UInt32(b[i + 3])
    }
}

func sha256(_ data: [UInt8]) -> [UInt8] {
    var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
    _ = CC_SHA256(data, CC_LONG(data.count), &digest)
    return digest
}

/// AES-256-CTR with a 128-bit big-endian counter, as Python's cryptography does it.
final class AesCtr {
    private var cryptor: CCCryptorRef?
    private var counter: [UInt8]
    private var block = [UInt8](repeating: 0, count: 16)
    private var used = 16

    init?(key: [UInt8], iv: [UInt8]) {
        counter = iv
        guard iv.count == 16 else { return nil }
        let status = CCCryptorCreate(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), key, key.count, nil, &cryptor)
        guard status == CCCryptorStatus(kCCSuccess) else { return nil }
    }

    deinit {
        if let cryptor { CCCryptorRelease(cryptor) }
    }

    func transform(_ data: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: data.count)
        for i in 0..<data.count {
            if used == 16 {
                var moved = 0
                let input = counter
                _ = CCCryptorUpdate(cryptor, input, 16, &block, 16, &moved)
                var j = 15
                while j >= 0 {
                    counter[j] &+= 1
                    if counter[j] != 0 { break }
                    j -= 1
                }
                used = 0
            }
            out[i] = data[i] ^ block[used]
            used += 1
        }
        return out
    }
}

/// Splits the upstream byte stream into whole MTProto transport packets, one WebSocket frame each.
final class MtProtoSplitter {
    private let proto: UInt32
    private var cipher: [UInt8] = []
    private var plain: [UInt8] = []
    private var disabled = false

    init(proto: UInt32) { self.proto = proto }

    func split(_ chunk: [UInt8], plain plainChunk: [UInt8]) -> [[UInt8]] {
        if chunk.isEmpty { return [] }
        if disabled { return [chunk] }
        cipher += chunk
        plain += plainChunk
        var parts: [[UInt8]] = []
        var offset = 0
        while offset < cipher.count {
            guard let length = nextLength(offset, cipher.count - offset) else { break }
            if length <= 0 {
                parts.append(Array(cipher[offset...]))
                offset = cipher.count
                disabled = true
                break
            }
            parts.append(Array(cipher[offset..<offset + length]))
            offset += length
        }
        if offset > 0 {
            cipher.removeFirst(offset)
            plain.removeFirst(offset)
        }
        return parts
    }

    func flush() -> [[UInt8]] {
        guard !cipher.isEmpty else { return [] }
        defer { cipher = []; plain = [] }
        return [cipher]
    }

    private func nextLength(_ offset: Int, _ available: Int) -> Int? {
        if available <= 0 { return nil }
        if proto == TelegramProxy.abridged {
            let first = plain[offset]
            let payload: Int
            let header: Int
            if first == 0x7F || first == 0xFF {
                if available < 4 { return nil }
                payload = (Int(plain[offset + 1]) | Int(plain[offset + 2]) << 8 | Int(plain[offset + 3]) << 16) * 4
                header = 4
            } else {
                payload = Int(first & 0x7F) * 4
                header = 1
            }
            if payload <= 0 { return 0 }
            return available < header + payload ? nil : header + payload
        }
        if proto == TelegramProxy.intermediate || proto == TelegramProxy.paddedIntermediate {
            if available < 4 { return nil }
            let payload = Int(TelegramProxy.le32(plain, offset) & 0x7FFF_FFFF)
            if payload <= 0 { return 0 }
            return available < 4 + payload ? nil : 4 + payload
        }
        return 0
    }
}

// MARK: - Encrypted DNS

struct DohServer {
    let name: String
    let host: String
    let addresses: [String]
}

enum EncryptedDNS {
    /// Reached by their own addresses, so resolving them never needs the system DNS we replace.
    static let servers = [
        DohServer(name: "Cloudflare", host: "cloudflare-dns.com", addresses: ["1.1.1.1", "1.0.0.1"]),
        DohServer(name: "Google", host: "dns.google", addresses: ["8.8.8.8", "8.8.4.4"]),
        DohServer(name: "Quad9", host: "dns.quad9.net", addresses: ["9.9.9.9", "149.112.112.112"]),
    ]
    static let loopback = "127.0.0.1"

    struct Question: Equatable {
        let id: UInt16
        let name: String
        let type: UInt16
    }

    /// One plain query: id, name and type; nil for responses, other opcodes, several questions or compression.
    static func parseQuery(_ p: [UInt8]) -> Question? {
        guard p.count >= 12 else { return nil }
        let id = be16(p, 0)
        let flags = be16(p, 2)
        if flags & 0x8000 != 0 { return nil }
        if (flags >> 11) & 0xF != 0 { return nil }
        guard be16(p, 4) == 1 else { return nil }
        var pos = 12
        var labels: [String] = []
        var total = 0
        while true {
            guard pos < p.count else { return nil }
            let len = Int(p[pos])
            pos += 1
            if len == 0 { break }
            guard len & 0xC0 == 0, pos + len <= p.count else { return nil }
            labels.append(String(decoding: p[pos..<pos + len], as: UTF8.self))
            total += len + 1
            pos += len
            if total > 254 { return nil }
        }
        guard pos + 4 <= p.count else { return nil }
        return Question(id: id, name: labels.joined(separator: ".").lowercased(), type: be16(p, pos))
    }

    static func withID(_ p: [UInt8], _ id: UInt16) -> [UInt8] {
        var copy = p
        if copy.count >= 2 { copy[0] = UInt8(id >> 8); copy[1] = UInt8(id & 0xFF) }
        return copy
    }

    /// RFC 8484 asks for id 0.
    static func forDoH(_ query: [UInt8]) -> [UInt8] { withID(query, 0) }

    /// RFC 1035 §4.2.2: 2-byte big-endian length prefix for DNS over TCP.
    static func frameTcp(_ message: [UInt8]) -> [UInt8] {
        let n = min(message.count, 65535)
        return [UInt8(n >> 8), UInt8(n & 0xFF)] + message.prefix(n)
    }

    /// Extracts one length-prefixed DNS message from a TCP stream buffer.
    static func unframeTcp(_ buffer: [UInt8]) -> (message: [UInt8], consumed: Int)? {
        guard buffer.count >= 2 else { return nil }
        let len = Int(buffer[0]) << 8 | Int(buffer[1])
        guard len >= 12, buffer.count >= 2 + len else { return nil }
        return (Array(buffer[2..<(2 + len)]), 2 + len)
    }

    /// SERVFAIL for a query no server answered: the system retries instead of waiting.
    static func servFail(_ query: [UInt8]) -> [UInt8] {
        let end = questionEnd(query)
        var r = Array(query.prefix(end > 0 ? end : 12))
        while r.count < 12 { r.append(0) }
        let rd = be16(r, 2) & 0x0100
        put16(&r, 2, 0x8000 | rd | 0x0080 | 2)
        put16(&r, 4, end > 0 ? 1 : 0)
        put16(&r, 6, 0)
        put16(&r, 8, 0)
        put16(&r, 10, 0)
        return r
    }

    static func isResponse(_ r: [UInt8]) -> Bool { r.count >= 12 && r[2] & 0x80 != 0 && questionEnd(r) > 0 }

    static func questionEnd(_ p: [UInt8]) -> Int {
        guard p.count >= 12, be16(p, 4) >= 1 else { return -1 }
        var pos = 12
        while pos < p.count {
            let len = Int(p[pos])
            pos += 1
            if len == 0 { return pos + 4 <= p.count ? pos + 4 : -1 }
            if len & 0xC0 == 0xC0 { return pos + 1 + 4 <= p.count ? pos + 1 + 4 : -1 }
            pos += len
        }
        return -1
    }

    enum Step: Equatable { case none, apply, restore, reapply }

    /// On while no VPN: ours. A VPN, the toggle off or the resolver down: the original.
    static func plan(enabled: Bool, vpnActive: Bool, resolverRunning: Bool, applied: Bool, networkChanged: Bool) -> Step {
        let want = enabled && !vpnActive && resolverRunning
        if !want { return applied ? .restore : .none }
        if !applied { return .apply }
        return networkChanged ? .reapply : .none
    }

    static func be16(_ b: [UInt8], _ i: Int) -> UInt16 { UInt16(b[i]) << 8 | UInt16(b[i + 1]) }

    static func put16(_ b: inout [UInt8], _ i: Int, _ v: UInt16) {
        b[i] = UInt8(v >> 8)
        b[i + 1] = UInt8(v & 0xFF)
    }
}

/// Order of DoH servers: the last one that answered goes first, a failed one sits out a cooldown.
final class DohRotation {
    static let cooldown: TimeInterval = 60
    private let count: Int
    private var coolUntil: [Date]
    private var preferred = 0
    private let lock = NSLock()

    init(count: Int) {
        self.count = count
        coolUntil = Array(repeating: .distantPast, count: count)
    }

    func order(now: Date = Date()) -> [Int] {
        lock.lock(); defer { lock.unlock() }
        let all = (0..<count).map { (preferred + $0) % count }
        let ready = all.filter { coolUntil[$0] <= now }
        return ready.isEmpty ? all : ready + all.filter { !ready.contains($0) }
    }

    func success(_ i: Int) {
        lock.lock(); defer { lock.unlock() }
        preferred = i
        coolUntil[i] = .distantPast
    }

    func failure(_ i: Int, now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        coolUntil[i] = now.addingTimeInterval(Self.cooldown)
    }
}

// MARK: - «Не открывается сайт»

enum SiteStep: Int, CaseIterable { case dns, tcp, tls, quic }

enum SiteResult: Equatable { case pending, ok, blocked, timeout, substituted, skipped }

enum SiteCheck {
    /// Host to check and to add to the list: from a URL or a bare name, lower case, IDN as punycode, no www.
    static func target(_ input: String) -> String? {
        guard let parsed = HostParser.parse(input) else { return nil }
        if parsed.kind == .domain {
            var host = parsed.value.lowercased()
            if host.hasPrefix("www."), host.filter({ $0 == "." }).count >= 2 { host = String(host.dropFirst(4)) }
            return host
        }
        return parsed.value.contains("/") ? nil : parsed.value
    }

    static func isIP(_ target: String) -> Bool { HostParser.parse(target)?.isIP == true }

    static func title(_ step: SiteStep) -> String {
        switch step {
        case .dns: return "Адрес сайта"
        case .tcp: return "Соединение"
        case .tls: return "Защищённое соединение"
        case .quic: return "QUIC"
        }
    }

    static func word(_ result: SiteResult) -> String {
        switch result {
        case .ok: return "проходит"
        case .blocked: return "сброс"
        case .timeout: return "нет ответа"
        case .substituted: return "подменён"
        case .skipped: return "—"
        case .pending: return "проверяем"
        }
    }

    static func verdict(_ r: [SiteStep: SiteResult]) -> String {
        func get(_ s: SiteStep) -> SiteResult { r[s] ?? .pending }
        if SiteStep.allCases.contains(where: { get($0) == .pending }) { return "" }
        if get(.dns) == .substituted { return "Провайдер подменяет адрес сайта. Поможет зашифрованный DNS." }
        if [.blocked, .timeout].contains(get(.dns)) { return "Адрес сайта не находится. Возможно, сайт не существует." }
        if [.blocked, .timeout].contains(get(.tcp)) { return "Сайт недоступен по адресу. Обход здесь не поможет." }
        if [.blocked, .timeout].contains(get(.tls)) { return "Блокируют по имени сайта. Добавьте его в список обхода." }
        if [.blocked, .timeout].contains(get(.quic)) { return "Блокируют QUIC. Браузер откроет сайт по TCP, но медленнее." }
        return "Сайт открывается."
    }

    static func offerAdd(_ r: [SiteStep: SiteResult]) -> Bool {
        guard r[.tcp] == .ok else { return false }
        return [.blocked, .timeout].contains(r[.tls] ?? .pending) || [.blocked, .timeout].contains(r[.quic] ?? .pending)
    }
}

// MARK: - Errors, updates, background checks

enum EngineErrors {
    struct Explained: Equatable {
        let text: String
        let offerDiagnostics: Bool
        var silent = false
    }

    static func explain(_ raw: String?) -> Explained {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        if lower.contains("-60006") || lower.contains("errauthorizationcanceled") || lower.contains("user canceled") || lower.contains("отменено пользователем") {
            return Explained(text: "", offerDiagnostics: false, silent: true)
        }
        if lower.contains("pf did not load") || lower.contains("pfctl") {
            return Explained(text: "macOS не приняла правила перенаправления. Выключите другие фильтры трафика и включите снова.", offerDiagnostics: true)
        }
        if lower.contains("did not stay running") || lower.contains("не запустился") || lower.contains("utunws2") {
            return Explained(text: "Обход не запустился. Попробуйте другой способ или откройте диагностику.", offerDiagnostics: true)
        }
        if lower.contains("контрольн") || lower.contains("checksum") { return Explained(text: text, offerDiagnostics: false) }
        if lower.contains("timed out") || lower.contains("timeout") || lower.contains("network is unreachable") || lower.contains("no such host") {
            return Explained(text: "Нет связи с сервером. Проверьте интернет и повторите.", offerDiagnostics: false)
        }
        return Explained(text: text, offerDiagnostics: false)
    }
}

enum UpdateIntegrity {
    /// nil when the file matches; otherwise why it is refused. A release without a sha256 digest is refused.
    static func check(digest: String?, actualHex: String) -> String? {
        guard let digest, digest.lowercased().hasPrefix("sha256:"), digest.count == 7 + 64 else {
            return "У релиза нет контрольной суммы, обновление не установлено. Попробуйте позже."
        }
        return digest.dropFirst(7).lowercased() == actualHex.lowercased()
            ? nil
            : "Файл обновления повреждён: контрольная сумма не совпала. Попробуйте ещё раз."
    }
}

/// Background checks: one failed probe is noise, two in a row is a fault.
final class FaultDebounce {
    private var failures = 0
    let needed: Int
    init(needed: Int = 2) { self.needed = needed }

    /// Whether the service should show as failing.
    func report(ok: Bool, visible: Bool) -> Bool {
        failures = ok ? 0 : failures + 1
        return !ok && (visible || failures >= needed)
    }
}

/// The YouTube page opens without the bypass too often; video comes from a googlevideo node.
enum GoogleVideo {
    static let mappingURL = "https://redirector.googlevideo.com/report_mapping?di=no"
    // report_mapping names the node like "fra16s12"; the sn- host spells the same name with this cipher
    private static let plain = Array("0123456789abcdefghijklmnopqrstuvwxyz")
    private static let cipher = Array("7elsz6dkry5cjqx4bipw3ahov29gnu08fmt1")

    static func cacheHost(_ mapping: String?) -> String? {
        guard let mapping, let arrow = mapping.range(of: "=>") else { return nil }
        let rest = mapping[arrow.upperBound...].drop { $0 == " " || $0 == "\t" }
        let name = String(rest.prefix { !$0.isWhitespace && $0 != "(" }).lowercased()
        guard (3...40).contains(name.count), name.first != "-", name.last != "-" else { return nil }
        var sn = ""
        for ch in name {
            if ch == "-" { sn.append("-"); continue }
            guard let at = plain.firstIndex(of: ch) else { return nil }
            sn.append(cipher[at])
        }
        return "rr1---sn-" + sn + ".googlevideo.com"
    }
}

/// Built-in lists follow the app version unless the user edited them.
enum DefaultListRefresh {
    /// ipset-all.txt ships as a stub and is filled by «Обновить списки».
    static let managed = ["list-general.txt", "list-google.txt", "list-exclude.txt", "ipset-exclude.txt"]

    enum Decision { case keep, replace, record }

    static func decide(current: String?, recorded: String?, bundled: String, currentLines: Int, bundledLines: Int) -> Decision {
        guard let current else { return .replace }
        if current == bundled { return recorded == bundled ? .keep : .record }
        if let recorded { return current == recorded ? .replace : .keep }
        // no record yet: a copy smaller than ours is an older default, a bigger one came from «Обновить» or the user
        return currentLines < bundledLines ? .replace : .keep
    }
}

/// networksetup speaks service names («Wi-Fi»), the route table device names («en0»).
enum NetworkServices {
    /// The service for a device from `networksetup -listnetworkserviceorder`; nil when it is not there or disabled.
    static func service(forDevice device: String, order: String) -> String? {
        guard !device.isEmpty else { return nil }
        var name: String?
        for raw in order.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("(Hardware Port:") {
                if line.contains("Device: " + device + ")"), let name { return name }
                name = nil
            } else if line.hasPrefix("("), let close = line.firstIndex(of: ")") {
                let tag = line[line.index(after: line.startIndex)..<close]
                // "(*)" marks a disabled service
                name = tag == "*" ? nil : String(line[line.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}

// MARK: - Proxy for phones on the local network

/// One port for HTTP CONNECT / plain HTTP (Wi-Fi proxy on a phone) and SOCKS5 (Telegram), local network only.
enum LanProxy {
    static let defaultPort = 8080

    enum Kind: Equatable { case socks5, http }

    /// SOCKS5 opens with its version byte; anything else is read as an HTTP request.
    static func kind(firstByte: UInt8) -> Kind { firstByte == 5 ? .socks5 : .http }

    static func ipv4(_ s: String) -> UInt32? {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var v: UInt32 = 0
        for p in parts {
            guard !p.isEmpty, p.count <= 3, let n = UInt32(p), n <= 255 else { return nil }
            v = v << 8 | n
        }
        return v
    }

    private static func inRange(_ v: UInt32, _ cidr: String) -> Bool {
        let parts = cidr.split(separator: "/")
        guard parts.count == 2, let base = ipv4(String(parts[0])), let bits = UInt32(parts[1]) else { return false }
        let mask: UInt32 = bits == 0 ? 0 : ~UInt32(0) << (32 - bits)
        return v & mask == base & mask
    }

    private static let privateV4 = ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "127.0.0.0/8"]

    /// Clients we serve: private and link-local ranges (and loopback), nothing from outside.
    static func isAllowedClient(_ address: String) -> Bool {
        var a = address.lowercased()
        if let pct = a.firstIndex(of: "%") { a = String(a[..<pct]) }
        if a.hasPrefix("::ffff:") { a = String(a.dropFirst(7)) }
        if let v = ipv4(a) { return privateV4.contains { inRange(v, $0) } }
        guard a.contains(":") else { return false }
        if a == "::1" { return true }
        if a.hasPrefix("fe8") || a.hasPrefix("fe9") || a.hasPrefix("fea") || a.hasPrefix("feb") { return true }
        return a.hasPrefix("fc") || a.hasPrefix("fd")
    }

    private static let telegramV4 = [
        "91.108.4.0/22", "91.108.8.0/22", "91.108.12.0/22", "91.108.16.0/22", "91.108.20.0/22", "91.108.56.0/22",
        "91.105.192.0/23", "95.161.64.0/20", "149.154.160.0/20", "185.76.151.0/24",
    ]

    static func isTelegram(_ address: String) -> Bool {
        guard let v = ipv4(address) else { return false }
        return telegramV4.contains { inRange(v, $0) }
    }

    struct HttpRequest: Equatable {
        let connect: Bool
        let host: String
        let port: UInt16
        /// For plain HTTP: the head to send upstream, origin-form and without proxy headers.
        let forward: String
    }

    static func splitHostPort(_ s: String, defaultPort: UInt16) -> (String, UInt16)? {
        var host = s
        var port = defaultPort
        if s.hasPrefix("[") {
            guard let end = s.firstIndex(of: "]") else { return nil }
            host = String(s[s.index(after: s.startIndex)..<end])
            let rest = s[s.index(after: end)...]
            if rest.hasPrefix(":") { guard let p = UInt16(rest.dropFirst()) else { return nil }; port = p }
        } else if let colon = s.lastIndex(of: ":") {
            host = String(s[..<colon])
            guard let p = UInt16(s[s.index(after: colon)...]) else { return nil }
            port = p
        }
        return host.isEmpty || port == 0 ? nil : (host, port)
    }

    static func parseHttp(_ head: String) -> HttpRequest? {
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard first.count == 3 else { return nil }
        let method = first[0].uppercased()
        if method == "CONNECT" {
            guard let target = splitHostPort(first[1], defaultPort: 443) else { return nil }
            return HttpRequest(connect: true, host: target.0, port: target.1, forward: "")
        }
        guard first[1].lowercased().hasPrefix("http://") else { return nil }
        let rest = first[1].dropFirst(7)
        let slash = rest.firstIndex(of: "/") ?? rest.endIndex
        guard let target = splitHostPort(String(rest[..<slash]), defaultPort: 80) else { return nil }
        let path = slash == rest.endIndex ? "/" : String(rest[slash...])
        let kept = lines.filter { line in
            let l = line.lowercased()
            return !l.hasPrefix("proxy-connection:") && !l.hasPrefix("proxy-authorization:")
        }
        let headers = kept.filter { !$0.isEmpty }
        let forward = ([first[0] + " " + path + " " + first[2]] + headers).joined(separator: "\r\n") + "\r\n\r\n"
        return HttpRequest(connect: false, host: target.0, port: target.1, forward: forward)
    }

    /// Opens Telegram's "add proxy" screen when scanned with the phone camera.
    static func telegramLink(host: String, port: Int) -> String { "tg://socks?server=\(host)&port=\(port)" }
}
