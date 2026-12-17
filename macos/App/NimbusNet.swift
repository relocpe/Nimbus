import Foundation
import Network
import Security

// Network side of the Telegram proxy, the encrypted DNS resolver and «Не открывается сайт».

enum NetError: Error { case timeout, closed, refused, protocolError(String) }

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func fire() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

/// A started NWConnection with async send/receive and a read buffer.
final class Conn: @unchecked Sendable {
    let connection: NWConnection
    private var buffer: [UInt8] = []

    init(_ connection: NWConnection) { self.connection = connection }

    static func tls(sni: String?, verify: Bool) -> NWProtocolTLS.Options {
        let options = NWProtocolTLS.Options()
        if let sni { sec_protocol_options_set_tls_server_name(options.securityProtocolOptions, sni) }
        if !verify {
            // domain fronting: the certificate is for the fronting name, not checked
            sec_protocol_options_set_verify_block(options.securityProtocolOptions, { _, _, complete in complete(true) }, DispatchQueue.global())
        }
        return options
    }

    /// Connects to host:port; throws on refusal, failure or timeout.
    static func open(host: String, port: UInt16, tls: NWProtocolTLS.Options? = nil, timeout: TimeInterval) async throws -> Conn {
        let params = tls.map { NWParameters(tls: $0) } ?? NWParameters.tcp
        if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options { tcp.noDelay = true }
        return try await open(NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 443, using: params), timeout: timeout)
    }

    static func open(_ connection: NWConnection, timeout: TimeInterval) async throws -> Conn {
        let queue = DispatchQueue(label: "nimbus.net")
        let once = Once()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Conn, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.fire() { continuation.resume(returning: Conn(connection)) }
                case .failed(let error):
                    if once.fire() {
                        connection.cancel()
                        continuation.resume(throwing: error)
                    }
                case .waiting:
                    // not a failure: no route yet, or the local network permission is still pending.
                    // The connection turns ready once it can go on; the timeout below ends it otherwise.
                    break
                case .cancelled:
                    if once.fire() { continuation.resume(throwing: NetError.closed) }
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                if once.fire() {
                    connection.cancel()
                    continuation.resume(throwing: NetError.timeout)
                }
            }
        }
    }

    func send(_ data: [UInt8]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: Data(data), completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    /// Next chunk; empty at the end of the stream.
    func receive() async throws -> [UInt8] {
        if !buffer.isEmpty {
            defer { buffer = [] }
            return buffer
        }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[UInt8], Error>) in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
                if let data, !data.isEmpty { continuation.resume(returning: [UInt8](data)); return }
                if let error { continuation.resume(throwing: error); return }
                _ = isComplete
                continuation.resume(returning: [])
            }
        }
    }

    func readExactly(_ count: Int) async throws -> [UInt8] {
        while buffer.count < count {
            let chunk = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[UInt8], Error>) in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, error in
                    if let data, !data.isEmpty { continuation.resume(returning: [UInt8](data)); return }
                    if let error { continuation.resume(throwing: error); return }
                    continuation.resume(returning: [])
                }
            }
            if chunk.isEmpty { throw NetError.closed }
            buffer += chunk
        }
        let out = Array(buffer[0..<count])
        buffer.removeFirst(count)
        return out
    }

    /// HTTP head up to the blank line.
    func readHead(limit: Int = 16384) async throws -> String {
        var head: [UInt8] = []
        let end: [UInt8] = [13, 10, 13, 10]
        while true {
            head += try await readExactly(1)
            if head.count >= 4, Array(head.suffix(4)) == end { break }
            if head.count > limit { throw NetError.protocolError("header too long") }
        }
        return String(decoding: head, as: UTF8.self)
    }

    func cancel() { connection.cancel() }
}

/// Just enough of a WebSocket client: binary frames over TLS to a chosen address with a chosen SNI.
final class RawWebSocket: @unchecked Sendable {
    private let conn: Conn
    private let writeLock = NSLock()

    private init(_ conn: Conn) { self.conn = conn }

    /// - Parameters: target is the address to connect to; domain goes in Host (and SNI unless sni is given).
    static func connect(target: String, domain: String, sni: String?, timeout: TimeInterval, path: String = TelegramProxy.wsPath) async throws -> RawWebSocket {
        let conn = try await Conn.open(host: target, port: 443, tls: Conn.tls(sni: sni ?? domain, verify: sni == nil), timeout: timeout)
        do {
            let key = Data(TelegramProxy.secureRandom(16)).base64EncodedString()
            let request = "GET \(path) HTTP/1.1\r\nHost: \(domain)\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: \(key)\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Protocol: binary\r\n\r\n"
            try await conn.send(Array(request.utf8))
            let head = try await withTimeout(timeout) { try await conn.readHead() }
            let status = head.split(separator: "\r\n").first.map(String.init) ?? ""
            let parts = status.split(separator: " ")
            guard parts.count >= 2, parts[1] == "101" else { throw NetError.protocolError("WebSocket: " + status) }
            return RawWebSocket(conn)
        } catch {
            conn.cancel()
            throw error
        }
    }

    func send(_ data: [UInt8]) async throws { try await sendFrame(0x2, data) }

    private func sendFrame(_ opcode: UInt8, _ data: [UInt8]) async throws {
        var frame: [UInt8] = [0x80 | opcode]
        if data.count < 126 {
            frame.append(0x80 | UInt8(data.count))
        } else if data.count <= 0xFFFF {
            frame += [UInt8(0x80 | 126), UInt8(data.count >> 8), UInt8(data.count & 0xFF)]
        } else {
            frame.append(UInt8(0x80 | 127))
            for shift in stride(from: 56, through: 0, by: -8) { frame.append(UInt8((UInt64(data.count) >> UInt64(shift)) & 0xFF)) }
        }
        let mask = TelegramProxy.secureRandom(4)
        frame += mask
        frame.reserveCapacity(frame.count + data.count)
        for (i, byte) in data.enumerated() { frame.append(byte ^ mask[i & 3]) }
        try await conn.send(frame)
    }

    /// Next binary message; nil once the server closes.
    func receive() async throws -> [UInt8]? {
        var message: [UInt8] = []
        while true {
            let head = try await conn.readExactly(2)
            let fin = head[0] & 0x80 != 0
            let opcode = head[0] & 0x0F
            let masked = head[1] & 0x80 != 0
            var length = UInt64(head[1] & 0x7F)
            if length == 126 {
                let b = try await conn.readExactly(2)
                length = UInt64(b[0]) << 8 | UInt64(b[1])
            } else if length == 127 {
                let b = try await conn.readExactly(8)
                length = b.reduce(0) { $0 << 8 | UInt64($1) }
            }
            guard length < 16 << 20 else { throw NetError.protocolError("frame too big") }
            var mask: [UInt8] = []
            if masked { mask = try await conn.readExactly(4) }
            var payload: [UInt8] = []
            if length > 0 { payload = try await conn.readExactly(Int(length)) }
            if masked { for i in payload.indices { payload[i] ^= mask[i & 3] } }
            switch opcode {
            case 0x8:
                return nil
            case 0x9:
                try await sendFrame(0xA, payload)
            case 0xA:
                break
            default:
                message += payload
                if fin { return message }
            }
        }
    }

    func close() { conn.cancel() }
}

func withTimeout<T>(_ seconds: TimeInterval, _ body: @escaping () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await body() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw NetError.timeout
        }
        guard let first = try await group.next() else { throw NetError.timeout }
        group.cancelAll()
        return first
    }
}

// MARK: - Telegram

/// Local MTProto proxy on 127.0.0.1: the client's obfuscated2 stream goes to Telegram over WebSocket/TLS,
/// with the fallbacks of Flowseal/tg-ws-proxy (MIT): WS front direct, then fronted, then Cloudflare domains, then TCP.
final class TelegramService: @unchecked Sendable {
    private var listener: NWListener?
    private var secret: [UInt8] = []
    private let queue = DispatchQueue(label: "nimbus.telegram")
    private(set) var port = 0
    var running: Bool { listener != nil }

    /// Binds 127.0.0.1:port; completion on the main queue with nil or the reason.
    func start(port: Int, secretHex: String, completion: @escaping (Error?) -> Void) {
        stop()
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { completion(NetError.refused); return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
        params.allowLocalEndpointReuse = true
        let listener: NWListener
        do { listener = try NWListener(using: params) } catch { completion(error); return }
        secret = TelegramProxy.hexBytes(secretHex)
        self.port = port
        let once = Once()
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if once.fire() { DispatchQueue.main.async { completion(nil) } }
            case .failed(let error):
                listener.cancel()
                if once.fire() { DispatchQueue.main.async { self?.listener = nil; completion(error) } }
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            connection.start(queue: self.queue)
            let secret = self.secret
            Task.detached { await TelegramService.handle(Conn(connection), secret: secret) }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    /// TLS plus the WebSocket upgrade to DC 2; the time in ms, nil when Telegram does not answer.
    static func probe() async -> Int? {
        guard let target = TelegramProxy.wsTargets[2] else { return nil }
        let started = Date()
        do {
            let ws = try await RawWebSocket.connect(target: target, domain: TelegramProxy.wsDomains(dc: 2, media: false)[0], sni: nil, timeout: 6)
            ws.close()
            return Int((Date().timeIntervalSince(started) * 1000).rounded())
        } catch {
            return nil
        }
    }

    private static func handle(_ client: Conn, secret: [UInt8]) async {
        defer { client.cancel() }
        guard let handshake = try? await withTimeout(10, { try await client.readExactly(TelegramProxy.handshakeLength) }),
              let initPacket = TelegramProxy.parseInit(handshake, secret: secret) else { return }
        let relay = TelegramProxy.relayInit(proto: initPacket.proto, dcIndex: initPacket.dcIndex)
        guard let ciphers = TelegramProxy.buildCiphers(clientPrekeyAndIV: initPacket.prekeyAndIV, secret: secret, relayInit: relay) else { return }
        if let ws = await connectWebSocket(initPacket) {
            defer { ws.close() }
            guard (try? await ws.send(relay)) != nil else { return }
            await bridge(client, ws, ciphers, MtProtoSplitter(proto: initPacket.proto))
            return
        }
        let table = initPacket.testDC ? TelegramProxy.testDcIPs : TelegramProxy.dcIPs
        guard let ip = table[initPacket.dc], let upstream = try? await Conn.open(host: ip, port: 443, timeout: 10) else { return }
        defer { upstream.cancel() }
        guard (try? await upstream.send(relay)) != nil else { return }
        await bridgeTCP(client, upstream, ciphers)
    }

    private static func connectWebSocket(_ i: TelegramProxy.ClientInit) async -> RawWebSocket? {
        if !i.testDC, let target = TelegramProxy.wsTargets[i.dc] {
            for domain in TelegramProxy.wsDomains(dc: i.dc, media: i.media) {
                for fronting in [false, true] {
                    if let ws = try? await RawWebSocket.connect(target: target, domain: domain, sni: fronting ? TelegramProxy.frontingSNI : nil, timeout: fronting ? 7 : 8) {
                        return ws
                    }
                }
            }
        }
        if !i.testDC {
            for base in TelegramProxy.cfDomains.shuffled().prefix(4) {
                let host = "kws\(i.dc).\(base)"
                if let ws = try? await RawWebSocket.connect(target: host, domain: host, sni: nil, timeout: 5) { return ws }
            }
        }
        return nil
    }

    private static func bridge(_ client: Conn, _ ws: RawWebSocket, _ c: TelegramProxy.Ciphers, _ splitter: MtProtoSplitter) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                while true {
                    guard let data = try? await client.receive(), !data.isEmpty else {
                        for tail in splitter.flush() { try? await ws.send(tail) }
                        return
                    }
                    let plain = c.clientDecrypt.transform(data)
                    let encrypted = c.telegramEncrypt.transform(plain)
                    for part in splitter.split(encrypted, plain: plain) {
                        guard (try? await ws.send(part)) != nil else { return }
                    }
                }
            }
            group.addTask {
                while true {
                    guard let message = try? await ws.receive() else { return }
                    let plain = c.telegramDecrypt.transform(message)
                    guard (try? await client.send(c.clientEncrypt.transform(plain))) != nil else { return }
                }
            }
            await group.next()
            client.cancel()
            ws.close()
            group.cancelAll()
        }
    }

    private static func bridgeTCP(_ client: Conn, _ upstream: Conn, _ c: TelegramProxy.Ciphers) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                while let data = try? await client.receive(), !data.isEmpty {
                    guard (try? await upstream.send(c.telegramEncrypt.transform(c.clientDecrypt.transform(data)))) != nil else { return }
                }
            }
            group.addTask {
                while let data = try? await upstream.receive(), !data.isEmpty {
                    guard (try? await client.send(c.clientEncrypt.transform(c.telegramDecrypt.transform(data)))) != nil else { return }
                }
            }
            await group.next()
            client.cancel()
            upstream.cancel()
            group.cancelAll()
        }
    }
}

// MARK: - Encrypted DNS resolver

/// Answers on 127.0.0.1:53 and sends every query over DoH to Cloudflare, Google or Quad9 by their own addresses.
final class DnsResolver: @unchecked Sendable {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "nimbus.dns")
    private let rotation = DohRotation(count: EncryptedDNS.servers.count)
    private var cache: [[UInt8]: (answer: [UInt8], until: Date)] = [:]
    private let cacheLock = NSLock()
    var running: Bool { listener != nil }

    func start(completion: @escaping (Error?) -> Void) {
        if listener != nil { completion(nil); return }
        let params = NWParameters.udp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: 53)
        params.allowLocalEndpointReuse = true
        let listener: NWListener
        do { listener = try NWListener(using: params) } catch { completion(error); return }
        let once = Once()
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if once.fire() { DispatchQueue.main.async { completion(nil) } }
            case .failed(let error):
                listener.cancel()
                if once.fire() { DispatchQueue.main.async { self?.listener = nil; completion(error) } }
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            connection.start(queue: self.queue)
            self.serve(connection)
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func serve(_ connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                let query = [UInt8](data)
                Task.detached {
                    if let answer = await self.resolve(query) {
                        connection.send(content: Data(answer), completion: .idempotent)
                    }
                }
            }
            if error == nil { self.serve(connection) } else { connection.cancel() }
        }
    }

    /// One query over DoH in rotation order; SERVFAIL when nobody answered.
    func resolve(_ query: [UInt8]) async -> [UInt8]? {
        guard let question = EncryptedDNS.parseQuery(query) else { return nil }
        let body = EncryptedDNS.forDoH(query)
        cacheLock.lock()
        let cached = cache[body]
        cacheLock.unlock()
        if let cached, cached.until > Date() { return EncryptedDNS.withID(cached.answer, question.id) }
        for index in rotation.order() {
            let server = EncryptedDNS.servers[index]
            if let answer = try? await withTimeout(4, { try await DnsResolver.post(body, to: server) }), EncryptedDNS.isResponse(answer) {
                rotation.success(index)
                cacheLock.lock()
                if cache.count > 2000 { cache.removeAll() }
                cache[body] = (answer, Date().addingTimeInterval(30))
                cacheLock.unlock()
                return EncryptedDNS.withID(answer, question.id)
            }
            rotation.failure(index)
        }
        return EncryptedDNS.servFail(query)
    }

    private static func post(_ body: [UInt8], to server: DohServer) async throws -> [UInt8] {
        var lastError: Error = NetError.closed
        for address in server.addresses {
            do {
                let conn = try await Conn.open(host: address, port: 443, tls: Conn.tls(sni: server.host, verify: true), timeout: 3)
                defer { conn.cancel() }
                let head = "POST /dns-query HTTP/1.1\r\nHost: \(server.host)\r\nContent-Type: application/dns-message\r\nAccept: application/dns-message\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                try await conn.send(Array(head.utf8) + body)
                let responseHead = try await conn.readHead().lowercased()
                guard responseHead.hasPrefix("http/1.1 200") || responseHead.hasPrefix("http/1.0 200") else { throw NetError.protocolError("status") }
                if let length = headerValue(responseHead, "content-length").flatMap({ Int($0) }) {
                    return try await conn.readExactly(length)
                }
                var all: [UInt8] = []
                while true {
                    let chunk = try await conn.receive()
                    if chunk.isEmpty || all.count > 65536 { break }
                    all += chunk
                }
                return headerValue(responseHead, "transfer-encoding") == "chunked" ? dechunk(all) : all
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static func headerValue(_ head: String, _ name: String) -> String? {
        for line in head.split(separator: "\r\n") where line.hasPrefix(name + ":") {
            return line.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    static func dechunk(_ data: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var pos = 0
        while pos < data.count {
            guard let lineEnd = (pos..<data.count - 1).first(where: { data[$0] == 13 && data[$0 + 1] == 10 }) else { break }
            let sizeText = String(decoding: data[pos..<lineEnd], as: UTF8.self).split(separator: ";").first.map(String.init) ?? ""
            guard let size = Int(sizeText.trimmingCharacters(in: .whitespaces), radix: 16), size > 0 else { break }
            let start = lineEnd + 2
            guard start + size <= data.count else { break }
            out += data[start..<start + size]
            pos = start + size + 2
        }
        return out
    }
}

// MARK: - «Не открывается сайт»

enum SiteProbe {
    static func run(_ host: String, report: @escaping @MainActor (SiteStep, SiteResult) -> Void) async {
        let ip: String
        if SiteCheck.isIP(host) {
            ip = host
            await report(.dns, .skipped)
        } else {
            async let systemTask = DnsSubstitution.systemResolve(host)
            async let dohTask = DnsSubstitution.dohResolve(host)
            let system = await systemTask
            let doh = await dohTask
            if system.isEmpty && doh.isEmpty {
                await report(.dns, .blocked)
                for step in [SiteStep.tcp, .tls, .quic] { await report(step, .skipped) }
                return
            }
            let systemReal = await DnsSubstitution.anyReal(host, system)
            var dohReal = false
            if !systemReal { dohReal = await DnsSubstitution.anyReal(host, doh.filter { !system.contains($0) }) }
            let substituted = !systemReal && dohReal && !doh.contains(where: { system.contains($0) })
            await report(.dns, substituted ? .substituted : .ok)
            ip = substituted ? doh[0] : (system.first ?? doh[0])
        }
        let tcp = await connect(NWConnection(host: NWEndpoint.Host(ip), port: 443, using: .tcp), timeout: 5)
        await report(.tcp, tcp)
        guard tcp == .ok else {
            await report(.tls, .skipped)
            await report(.quic, .skipped)
            return
        }
        let tlsParams = NWParameters(tls: Conn.tls(sni: SiteCheck.isIP(host) ? nil : host, verify: true))
        await report(.tls, await connect(NWConnection(host: NWEndpoint.Host(ip), port: 443, using: tlsParams), timeout: 6))
        if SiteCheck.isIP(host) {
            await report(.quic, .skipped)
            return
        }
        let quic = NWProtocolQUIC.Options(alpn: ["h3"])
        sec_protocol_options_set_tls_server_name(quic.securityProtocolOptions, host)
        await report(.quic, await connect(NWConnection(host: NWEndpoint.Host(ip), port: 443, using: NWParameters(quic: quic)), timeout: 6))
    }

    /// Ready is a pass; a refusal or reset is a block; silence is a timeout.
    private static func connect(_ connection: NWConnection, timeout: TimeInterval) async -> SiteResult {
        do {
            let conn = try await Conn.open(connection, timeout: timeout)
            conn.cancel()
            return .ok
        } catch NetError.timeout {
            return .timeout
        } catch {
            return .blocked
        }
    }
}

extension DnsResolver {
    /// DNS-over-HTTPS by the server's own address (no system DNS), JSON answers, for the DNS substitution check.
    static func jsonAnswers(host: String, type: String = "A") async -> [String] {
        let servers: [(ip: String, name: String)] = [("1.1.1.1", "cloudflare-dns.com"), ("8.8.8.8", "dns.google")]
        for server in servers {
            let query = "/dns-query?name=\(host)&type=\(type)"
            let result: [String]? = try? await withTimeout(6) {
                let conn = try await Conn.open(host: server.ip, port: 443, tls: Conn.tls(sni: server.name, verify: true), timeout: 4)
                defer { conn.cancel() }
                let head = "GET \(query) HTTP/1.1\r\nHost: \(server.name)\r\nAccept: application/dns-json\r\nConnection: close\r\n\r\n"
                try await conn.send(Array(head.utf8))
                let responseHead = try await conn.readHead()
                guard responseHead.lowercased().hasPrefix("http/1.1 200") else { throw NetError.protocolError("status") }
                var body: [UInt8] = []
                while body.count < 65536 {
                    let chunk = try await conn.receive()
                    if chunk.isEmpty { break }
                    body += chunk
                }
                let text = DnsResolver.dechunkIfNeeded(responseHead, body)
                guard let json = try? JSONSerialization.jsonObject(with: Data(text)) as? [String: Any],
                      let answers = json["Answer"] as? [[String: Any]] else { return [] }
                return answers.compactMap { a in (a["type"] as? Int) == 1 ? a["data"] as? String : nil }
            }
            if let result, !result.isEmpty { return result }
        }
        return []
    }

    static func dechunkIfNeeded(_ head: String, _ body: [UInt8]) -> [UInt8] {
        head.lowercased().contains("transfer-encoding: chunked") ? dechunk(body) : body
    }
}
