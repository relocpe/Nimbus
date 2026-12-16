import Foundation
import Network
import Security

enum DnsVerdict: Equatable {
    case none, checking, ok, substituted, unknown

    var text: String {
        switch self {
        case .ok: return "В порядке"
        case .substituted: return "Подменяется"
        case .unknown: return "Не удалось проверить"
        case .checking: return "Проверяем…"
        case .none: return "Не проверено"
        }
    }

    var level: String { self == .substituted || self == .unknown ? "WARN" : "OK" }
    var checked: Bool { self != .none }
}

/// DNS substitution check, same idea as on Windows: resolve discord.com and youtube.com the way the system
/// does and over DNS-over-HTTPS, open TLS to each address with the real host name. If the system sends us
/// somewhere that doesn't answer for that host while DoH gives a real address, the provider swaps answers.
enum DnsSubstitution {
    static let hosts = ["discord.com", "www.youtube.com"]

    struct Sample {
        var systemResolved = false
        var systemReal = false
        var dohResolved = false
        var dohReal = false
    }

    static func classify(_ samples: [Sample]) -> DnsVerdict {
        var compared = 0
        for s in samples {
            if s.systemResolved && s.systemReal { compared += 1; continue }
            if !s.dohResolved || !s.dohReal { continue }
            return .substituted
        }
        return compared > 0 ? .ok : .unknown
    }

    static func run() async -> DnsVerdict {
        var samples: [Sample] = []
        for host in hosts {
            async let systemTask = systemResolve(host)
            async let dohTask = dohResolve(host)
            let system = await systemTask
            let doh = await dohTask
            var s = Sample(systemResolved: !system.isEmpty, dohResolved: !doh.isEmpty)
            s.systemReal = await anyReal(host, system)
            if s.systemReal && doh.contains(where: { system.contains($0) }) {
                s.dohReal = true
            } else {
                s.dohReal = await anyReal(host, doh.filter { !system.contains($0) })
            }
            samples.append(s)
        }
        return classify(samples)
    }

    static func isBogus(_ ip: String) -> Bool {
        if ip.hasPrefix("127.") || ip.hasPrefix("10.") || ip.hasPrefix("192.168.") || ip.hasPrefix("0.") { return true }
        let parts = ip.split(separator: ".")
        if parts.count == 4, parts[0] == "172", let second = Int(parts[1]), (16...31).contains(second) { return true }
        return ip.contains(":")
    }

    private static func systemResolve(_ host: String) async -> [String] {
        await Task.detached {
            var hints = addrinfo()
            hints.ai_family = AF_INET
            hints.ai_socktype = SOCK_STREAM
            var result: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, "443", &hints, &result) == 0 else { return [] }
            defer { freeaddrinfo(result) }
            var out: [String] = []
            var p = result
            while let cur = p {
                var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(cur.pointee.ai_addr, cur.pointee.ai_addrlen, &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
                    out.append(String(cString: buf))
                }
                p = cur.pointee.ai_next
            }
            return out
        }.value
    }

    private static func dohResolve(_ host: String) async -> [String] {
        for base in ["https://cloudflare-dns.com/dns-query?type=A&name=", "https://dns.google/resolve?type=A&name="] {
            guard let url = URL(string: base + host) else { continue }
            var request = URLRequest(url: url, timeoutInterval: 5)
            request.setValue("application/dns-json", forHTTPHeaderField: "Accept")
            guard let (data, _) = try? await URLSession.shared.data(for: request),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let answers = json["Answer"] as? [[String: Any]] else { continue }
            let ips = answers.compactMap { a -> String? in
                guard (a["type"] as? Int) == 1, let d = a["data"] as? String else { return nil }
                return d
            }
            if !ips.isEmpty { return ips }
        }
        return []
    }

    private static func anyReal(_ host: String, _ ips: [String]) async -> Bool {
        for ip in ips.filter({ !isBogus($0) }).prefix(3) {
            if await tlsOK(host: host, ip: ip) { return true }
        }
        return false
    }

    /// TLS to the address with the host name as SNI; true when the system trusts the certificate for that name.
    private static func tlsOK(host: String, ip: String) async -> Bool {
        await withCheckedContinuation { continuation in
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, host)
            let params = NWParameters(tls: tls)
            let connection = NWConnection(host: NWEndpoint.Host(ip), port: 443, using: params)
            let queue = DispatchQueue(label: "nimbus.dns.tls")
            var finished = false
            func finish(_ ok: Bool) {
                guard !finished else { return }
                finished = true
                connection.cancel()
                continuation.resume(returning: ok)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                case .waiting: finish(false)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 4) { finish(false) }
        }
    }
}

