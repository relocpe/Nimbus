import Foundation

// NimbusSupport.swift names Strategy, which lives in the app target.
struct Strategy: Equatable {
    let id: String
    let name: String
}

var failures = 0
var passed = 0
func check(_ ok: Bool, _ message: String, line: Int = #line) {
    if ok { passed += 1 } else { failures += 1; print("FAIL (line \(line)): \(message)") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ message: String, line: Int = #line) {
    if a == b { passed += 1 } else { failures += 1; print("FAIL (line \(line)): \(message): got \(a), expected \(b)") }
}
func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }
let H = TelegramProxy.hexBytes

// Vectors produced by Flowseal/tg-ws-proxy's own _try_handshake, _generate_relay_init and _build_crypto_ctx
// (same as windows/tests/Nimbus.Core.Tests/TelegramProxyTests.cs).
struct V { let handshake: String; let dc: Int; let media: Bool; let test: Bool; let proto: UInt32; let relay: String; let up: String; let toTelegram: String; let down: String; let toClient: String }
let secret = H("00112233445566778899aabbccddeeff")
let vectors = [
    V(handshake: "72667e012a9a10c775fe6d3c633ec330793620d6291301586c216bdf20c0280ce60d0fdc49aa008527c00fc2bbaa65327ff76097c29cefe79422b7fb2f49b0a9", dc: 2, media: false, test: false, proto: 0xEFEFEFEF, relay: "110e0a2a106b5d05c655975356808f7a8e2d8be67bbcb1b12f2e5cbdfd544a72cf15f941641e7c4ba9c9bb904c41a52f76d142bb0a3646adf37a5a6983792368", up: "3c136ca5d5a562fcfb55777fd9c9782f972b93ad878a505e3304bb2df5cdca76ac42b2e305b088e259a9c06563eea8f0b84b684cf49240fe8a15f9cbe09437c945fc0b3e079419d19da215168322a7cbfaa1f93cf58f562efed3022233a3d4f7bddae4d744f20ed9cc10c14412ed495c4795654519be56ed96ce1d4f33d4374e", toTelegram: "3d1c4e69d947f624647c94bb1bf910c7586de6a1ded89e5f0e0b737a435601ded4bd75ba78aa4f8170e809de103bd16276984de77412d82096baf02e89b9f21364e4d70396184ef78ebeb378028fc9897c06b58110f622b258c16984da9c9d7ac408df6b14cb4c175a8067fc4176e3ae3f7094658beb30d3038ed423bd336d4a", down: "cb2d8d37fc0667a90785fdf504dfb27da82e0bdde28bc2a740b6cb21426a85679e9938c91f0c4b657136e62e5e09f7654831ceeb169b73c98e7e54b159e47905", toClient: "2509d7ca8c028b0fc16c0cec7e1725545d9da8be21d74b7f56375ecf2093277d385b4b97475ad276a5b606defaa13ce8daa1ef6b0554302562a57fda42d62929"),
    V(handshake: "81fa032dbbf19cfef623cc46513939637fc8f0ddc2e5d9a064ad769928394bc0aa4d030dd3b97085ee434f9b88615d4737083f1b0b9c6bbb3d84dcb08176d8b6", dc: 4, media: true, test: false, proto: 0xEEEEEEEE, relay: "11daeeef37b5ae5a286d599b159d3c843e31a521b448a5c1b4c042be499c3277610f2bf83b2b3afe3cfd42afe9f0181446f68bdca838944659b41c7d881ec5b4", up: "b5ba73e8ae413bcb402a239d4a653b05197e8d4d12d1fc61d9698e674df0f0a7dd36d2571253ca3c302fa8bb4219b2869291fed089ecd26cf7504615a853bff8d3bfbdf9043ddddf1551af6771f257a128e7bbdabefc491ca91ec9f5d6f18df33c41b5353a0262b9ed6ad13a75ad21929cb146ddd5b81bad38cb506c6ee3e241", toTelegram: "ff19a1160597642bad650ffcd3407b68e4718adfd73d6b2ebe8af446d711b52538dc5d8df7e2eab51e9c0e8eaf89d2a875d6372c438a7897c14fadff746115ce02f9c16ad53a8f4058709598f70fcadf095b4adc5c699175206135071ac90c908b0545895ea500811eabb5c28e9c1958279d18a7ca15a8ee7afde634ad7d042f", down: "65f44f499e2cffc4dc9624ae91a895ab01e5b804758ea195fb8bd91d59e2c000c63bb4fd0aceb45d280383b85c72257bb32a315a223ff17cd602fcfeec842707", toClient: "013269fdd1c2adde392c6f22eb6f4666e801b08ec10d958f9c454b134ab989ba91eb620a226ab68f0448595939a199694f048f759bf05573f42b8c57b3f38063"),
    V(handshake: "3a9b46deb6aee5c83e494be13bba1f2c509239b17230736122c6f66067c4e3ac516d718eabd2f7c2e9e6cef476dfe44c630e4bfb23e9c8d996a613d62201253a", dc: 3, media: false, test: true, proto: 0xDDDDDDDD, relay: "11de5aa44f18234f6366486313137b906966fc2c5b93bb15e1abc025419f07910cc45bd497d39277b4580e967bc60a0805d7389c60164d3ab35903f88009dd8a", up: "c6c7a93eee7867b728d9a1bd99998bf3ea149775a03cd32690fde8495be0ae5c14d875d56abb20cb5f47f434450b256741841fa3e64725244cbfc9fc985f08e3df5abb22d9920bfa1074e0eb5b5f0d9be993dd3c0a796a63190ff6c0defe0b765b32a30496a6cb8a1b8617812bfac8a9146891d04d0bb9fa6617c1796e6a656b", toTelegram: "31218048d35e3e8e136fdfc76ca7e680d7e5e4d2c80459192fc475b5acf32f1000b9a88e811790b9ea434565d94a762f976549130dbb4bc35d9b5701506b3ad7ac36bfa2017f903525333fff66e83756bbae608b9d3a76e1b0583031221c55a18dd0675dad29579317b4b8bc6b43e84a04786be456aca3c77ce7bf94c873a885", down: "a265579de45405563161ce6ea93201bb54feb011b7137e0ee4b7009af649536419a741a82a277a47cdfe9ea64fc8ca16adc3bade8c7f12e9c22b9a69fd8b5aa9", toClient: "6dcd69e19a392c354c2c7190553f38d49092e4cca174982e633072e55433b0899c05b4576a100d320572699f8e31f1af73ee40263f71e11d4608db2e13916b56"),
    V(handshake: "6719a66866fe93bf2acbc6816dc78cbc09c8d5ad4bd13e557780150938eef7d283913233fcc881564dddbad32ef9fad8e96210abce7c352a4d7b88956c3ffcaf", dc: 203, media: false, test: false, proto: 0xEEEEEEEE, relay: "110232816a5c1579ecad3111676d523a9345974ec1a827b7249ba6b8a2a058f7589962ae8002f26d9245ce8a9aa933175d4a985a957c85b504ca34e0040a2d0f", up: "da5efcab7755ed737c1940b5b41041e89cad35c3d1fdbdcaf09032eeb0e27e34649487a3bc65fadd0647227862c8a7ea0ed1e318b0d1ab3d88f4a0f96bb7141a725cff52106f1093569dcfbbd7c10970c06377cb848d566d0fa3898cc20b375813dde78a77c38d0b266c5faabf0452b0ada10ac08ab37fc17c71c8722a882f8b", toTelegram: "841b56850a659a0a7b33777277c4555a152adfef24468ce12b418c0c8119aa96754cc4905978ad8b5ef69f77d809729a592b4eae6c0ca915268addfce5037e997a3fbba9a61687a6314f1911dd27efe65970616b61593a432ea76ed9cf1736c474b1306c70d15523a89596db44730e24aefbf67fecb07d0d74f5af49b5d35d59", down: "626a642b914471be960d7fcb3e01f8e5b052240608aaad69f108b62aa37fb0b6663463fdd7a9bdaf9baaca1249c9ebd23acbd47504c9cfcf6d02dcb9cabea4b7", toClient: "77d9c474d15f0c5ce9a7857105c46b9a5ec990fefc89b9f5a2371b71add7d398ece818e4ef51937b9594c30ede75ac641ff68d88d0dc9ceaca6031657673b998"),
]

for (i, v) in vectors.enumerated() {
    guard let parsed = TelegramProxy.parseInit(H(v.handshake), secret: secret) else { check(false, "vector \(i) parses"); continue }
    eq(parsed.dc, v.dc, "dc \(i)")
    eq(parsed.media, v.media, "media \(i)")
    eq(parsed.testDC, v.test, "test dc \(i)")
    eq(parsed.proto, v.proto, "proto \(i)")
    let index = Int16(parsed.media ? -(parsed.dc + (parsed.testDC ? 10000 : 0)) : parsed.dc + (parsed.testDC ? 10000 : 0))
    let relay = TelegramProxy.relayInit(proto: parsed.proto, dcIndex: index) { n in n == 64 ? H(v.relay) : [0xAA, 0xBB] }
    eq(hex(relay), v.relay, "relay init \(i)")
    guard let c = TelegramProxy.buildCiphers(clientPrekeyAndIV: parsed.prekeyAndIV, secret: secret, relayInit: relay) else { check(false, "ciphers \(i)"); continue }
    eq(hex(c.telegramEncrypt.transform(c.clientDecrypt.transform(H(v.up)))), v.toTelegram, "to telegram \(i)")
    eq(hex(c.clientEncrypt.transform(c.telegramDecrypt.transform(H(v.down)))), v.toClient, "to client \(i)")
}
check(TelegramProxy.parseInit(H("cfd4aeb37e86243d2fb115e715dca3b870c1cd319f6b3f2bf0ea62e711ecd88f3936c6086cfc320659707f92d6e17ead37e5d339d5df9f89bfc6fc2412ddccf8"), secret: secret) == nil, "broken tag refused")
check(TelegramProxy.parseInit(H(vectors[0].handshake), secret: H("ffeeddccbbaa99887766554433221100")) == nil, "wrong secret refused")
check(TelegramProxy.parseInit([UInt8](repeating: 0, count: 10), secret: secret) == nil, "short init refused")

// reserved starts are skipped
var queue: [[UInt8]] = [[0xEF] + [UInt8](repeating: 1, count: 63), Array("GET ".utf8) + [UInt8](repeating: 1, count: 60), [7] + [UInt8](repeating: 0, count: 7) + [UInt8](repeating: 2, count: 56), [7] + [UInt8](repeating: 3, count: 63), [1, 2]]
let skipped = TelegramProxy.relayInit(proto: TelegramProxy.abridged, dcIndex: 2) { _ in queue.removeFirst() }
eq(skipped[0], 7, "first allowed start")
eq(skipped[1], 3, "zero bytes 4..7 skipped")

eq(TelegramProxy.cfDomains.prefix(3).map { $0 }, ["pclead.co.uk", "offshor.co.uk", "cakeisalie.co.uk"], "cf domains decode")
eq(TelegramProxy.wsDomains(dc: 2, media: false), ["kws2.web.telegram.org"], "ws dc2")
eq(TelegramProxy.wsDomains(dc: 4, media: true), ["kws4-1.web.telegram.org", "kws4.web.telegram.org"], "ws media")
eq(TelegramProxy.wsDomains(dc: 203, media: true), ["kws2-1.web.telegram.org", "kws2.web.telegram.org"], "ws 203")
check(TelegramProxy.isValidSecret(TelegramProxy.newSecret()), "new secret is valid")
check(!TelegramProxy.isValidSecret("xyz"), "bad secret")
check(TelegramProxy.isValidPort(1443) && !TelegramProxy.isValidPort(80) && !TelegramProxy.isValidPort(70000), "ports")
eq(TelegramProxy.link(port: 1443, secret: "00ff"), "tg://proxy?server=127.0.0.1&port=1443&secret=00ff", "link")

// splitter: one frame per packet
let abridgedPlain: [UInt8] = [2, 1, 1, 1, 1, 2, 2, 2, 2, 1, 9, 9, 9, 9]
let s1 = MtProtoSplitter(proto: TelegramProxy.abridged)
eq(s1.split(abridgedPlain, plain: abridgedPlain).map { $0.count }, [9, 5], "abridged packets")
let s2 = MtProtoSplitter(proto: TelegramProxy.intermediate)
let inter: [UInt8] = [4, 0, 0, 0, 1, 2, 3, 4, 8, 0, 0, 0, 1]
eq(s2.split(inter, plain: inter).map { $0.count }, [8], "intermediate holds a partial packet")
eq(s2.split([2, 3, 4, 5, 6, 7, 8], plain: [2, 3, 4, 5, 6, 7, 8]).map { $0.count }, [12], "intermediate completes it")
eq(s2.flush().count, 0, "nothing left")

// DNS wire format
let query: [UInt8] = [0x12, 0x34, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0, 7] + Array("Example".utf8) + [3] + Array("com".utf8) + [0, 0, 1, 0, 1]
let q = EncryptedDNS.parseQuery(query)
eq(q, EncryptedDNS.Question(id: 0x1234, name: "example.com", type: 1), "query parsed")
eq(Array(EncryptedDNS.forDoH(query).prefix(2)), [0, 0], "DoH id 0")
eq(Array(EncryptedDNS.withID(EncryptedDNS.forDoH(query), 0x1234).prefix(2)), [0x12, 0x34], "id back")
var response = query
response[2] = 0x81; response[3] = 0x80
check(EncryptedDNS.parseQuery(response) == nil, "a response is not a query")
check(EncryptedDNS.isResponse(response), "is response")
check(!EncryptedDNS.isResponse(query), "query is no response")
var compressed = query
compressed[12] = 0xC0
check(EncryptedDNS.parseQuery(compressed) == nil, "no compression in question")
check(EncryptedDNS.parseQuery(Array(query.prefix(20))) == nil, "truncated")
let fail = EncryptedDNS.servFail(query)
eq(fail.count, query.count, "servfail keeps the question")
eq(fail[3] & 0x0F, 2, "rcode servfail")
check(fail[2] & 0x80 != 0, "servfail is a response")
eq(Array(fail.prefix(2)), [0x12, 0x34], "servfail id")

// fallback order
let rotation = DohRotation(count: 3)
let now = Date()
eq(rotation.order(now: now), [0, 1, 2], "default order")
rotation.failure(0, now: now)
eq(rotation.order(now: now), [1, 2, 0], "failed one waits")
rotation.success(2)
eq(rotation.order(now: now), [2, 1, 0], "last good first")
eq(rotation.order(now: now.addingTimeInterval(61)), [2, 0, 1], "cooldown over")
rotation.failure(0, now: now); rotation.failure(1, now: now); rotation.failure(2, now: now)
eq(rotation.order(now: now).count, 3, "all failed: still try all")

// restore plan
eq(EncryptedDNS.plan(enabled: true, vpnActive: false, resolverRunning: true, applied: false, networkChanged: false), .apply, "apply")
eq(EncryptedDNS.plan(enabled: true, vpnActive: true, resolverRunning: true, applied: true, networkChanged: false), .restore, "vpn restores")
eq(EncryptedDNS.plan(enabled: false, vpnActive: false, resolverRunning: true, applied: true, networkChanged: false), .restore, "off restores")
eq(EncryptedDNS.plan(enabled: true, vpnActive: false, resolverRunning: false, applied: true, networkChanged: false), .restore, "resolver down restores")
eq(EncryptedDNS.plan(enabled: true, vpnActive: false, resolverRunning: true, applied: true, networkChanged: true), .reapply, "network change")
eq(EncryptedDNS.plan(enabled: false, vpnActive: false, resolverRunning: false, applied: false, networkChanged: true), .none, "nothing to do")

// «Не открывается сайт»: parsing and normalization
eq(SiteCheck.target("https://www.Example.com/watch?v=1"), "example.com", "url with www")
eq(SiteCheck.target("www.example.com"), "example.com", "bare www")
eq(SiteCheck.target("www.com"), "www.com", "www.com stays")
eq(SiteCheck.target("example.com:8443"), "example.com", "port")
eq(SiteCheck.target("пример.рф"), "xn--e1afmkfd.xn--p1ai", "punycode")
eq(SiteCheck.target("https://пример.рф/путь"), "xn--e1afmkfd.xn--p1ai", "punycode url")
eq(SiteCheck.target("203.0.113.9"), "203.0.113.9", "ip")
check(SiteCheck.target("203.0.113.0/24") == nil, "subnet is not a site")
check(SiteCheck.target("not a site") == nil, "garbage")
check(SiteCheck.target("") == nil, "empty")
let blockedTLS: [SiteStep: SiteResult] = [.dns: .ok, .tcp: .ok, .tls: .blocked, .quic: .timeout]
eq(SiteCheck.verdict(blockedTLS), "Блокируют по имени сайта. Добавьте его в список обхода.", "tls verdict")
check(SiteCheck.offerAdd(blockedTLS), "offer add on tls block")
check(!SiteCheck.offerAdd([.dns: .ok, .tcp: .blocked, .tls: .skipped, .quic: .skipped]), "no add when the site is down")
eq(SiteCheck.verdict([.dns: .substituted, .tcp: .ok, .tls: .ok, .quic: .ok]), "Провайдер подменяет адрес сайта. Поможет зашифрованный DNS.", "dns verdict")
eq(SiteCheck.verdict([.dns: .ok, .tcp: .ok]), "", "no verdict while pending")

// errors and updates
check(EngineErrors.explain("NSOSStatusErrorDomain -60006").silent, "cancelled password prompt is silent")
check(EngineErrors.explain("nimbus: pf did not load the redirect rules").offerDiagnostics, "pf error offers diagnostics")
eq(UpdateIntegrity.check(digest: nil, actualHex: "ab"), "У релиза нет контрольной суммы, обновление не установлено. Попробуйте позже.", "no digest refused")
let digest = "sha256:" + String(repeating: "a", count: 64)
check(UpdateIntegrity.check(digest: digest, actualHex: String(repeating: "A", count: 64)) == nil, "digest matches")
check(UpdateIntegrity.check(digest: digest, actualHex: String(repeating: "b", count: 64)) != nil, "digest mismatch")
let debounce = FaultDebounce()
check(!debounce.report(ok: false, visible: false), "one miss in the background")
check(debounce.report(ok: false, visible: false), "two misses")
check(!debounce.report(ok: true, visible: false), "ok resets")
check(debounce.report(ok: false, visible: true), "visible shows at once")

eq(GoogleVideo.cacheHost("203.0.113.5 => lax17s08 (203.0.113.0/24)"), "rr1---sn-a5mekn7r.googlevideo.com", "video node")
eq(GoogleVideo.cacheHost("203.0.113.5 => waw40s03 (203.0.113.0/24)\n"), "rr1---sn-f5fz7n7s.googlevideo.com", "video node newline")
eq(GoogleVideo.cacheHost("203.0.113.5 => renater-cdg1 (203.0.113.0/24)"), "rr1---sn-gxo5uxg-jqbe.googlevideo.com", "video node dash")
eq(GoogleVideo.cacheHost(""), nil, "empty mapping")
eq(GoogleVideo.cacheHost("<html>error</html>"), nil, "html mapping")
eq(GoogleVideo.cacheHost("203.0.113.5 => ../etc (x)"), nil, "bad mapping")

eq(DefaultListRefresh.decide(current: nil, recorded: nil, bundled: "B", currentLines: 0, bundledLines: 10), .replace, "missing list")
eq(DefaultListRefresh.decide(current: "B", recorded: "B", bundled: "B", currentLines: 10, bundledLines: 10), .keep, "same list")
eq(DefaultListRefresh.decide(current: "B", recorded: nil, bundled: "B", currentLines: 10, bundledLines: 10), .record, "record")
eq(DefaultListRefresh.decide(current: "A", recorded: "A", bundled: "B", currentLines: 8, bundledLines: 10), .replace, "old default")
eq(DefaultListRefresh.decide(current: "U", recorded: "A", bundled: "B", currentLines: 9, bundledLines: 10), .keep, "user edit")
eq(DefaultListRefresh.decide(current: "A", recorded: nil, bundled: "B", currentLines: 8, bundledLines: 10), .replace, "smaller, no record")
eq(DefaultListRefresh.decide(current: "A", recorded: nil, bundled: "B", currentLines: 30, bundledLines: 10), .keep, "bigger, no record")

let serviceOrder = """
An asterisk (*) denotes that a network service is disabled.
(1) Wi-Fi
(Hardware Port: Wi-Fi, Device: en0)

(2) USB 10/100/1000 LAN
(Hardware Port: USB 10/100/1000 LAN, Device: en7)

(*) Thunderbolt Bridge
(Hardware Port: Thunderbolt Bridge, Device: bridge0)
"""
eq(NetworkServices.service(forDevice: "en0", order: serviceOrder), "Wi-Fi", "service for en0")
eq(NetworkServices.service(forDevice: "en7", order: serviceOrder), "USB 10/100/1000 LAN", "service for en7")
eq(NetworkServices.service(forDevice: "en1", order: serviceOrder), nil, "unknown device")
eq(NetworkServices.service(forDevice: "bridge0", order: serviceOrder), nil, "disabled service")
eq(NetworkServices.service(forDevice: "en", order: serviceOrder), nil, "prefix is not a match")

// phone proxy
for ip in ["192.168.1.20", "10.0.0.7", "172.16.4.1", "172.31.255.254", "169.254.3.3", "127.0.0.1", "::1", "fe80::1%en0", "fd12::5", "::ffff:192.168.0.9"] {
    check(LanProxy.isAllowedClient(ip), "allowed \(ip)")
}
for ip in ["203.0.113.7", "172.32.0.1", "172.15.255.255", "192.169.0.1", "11.0.0.1", "2001:db8::1", "::ffff:203.0.113.7", "", "host.local", "192.168.1"] {
    check(!LanProxy.isAllowedClient(ip), "refused \(ip)")
}
eq(LanProxy.kind(firstByte: 5), .socks5, "socks5 byte")
eq(LanProxy.kind(firstByte: UInt8(ascii: "C")), .http, "connect byte")
eq(LanProxy.kind(firstByte: UInt8(ascii: "G")), .http, "get byte")
check(LanProxy.isTelegram("149.154.167.51"), "tg dc2")
check(LanProxy.isTelegram("91.108.56.130"), "tg dc5")
check(!LanProxy.isTelegram("203.0.113.9"), "not tg")
eq(LanProxy.parseHttp("CONNECT www.youtube.com:443 HTTP/1.1\r\nHost: www.youtube.com:443\r\n\r\n"),
   LanProxy.HttpRequest(connect: true, host: "www.youtube.com", port: 443, forward: ""), "connect")
eq(LanProxy.parseHttp("CONNECT [2001:db8::1]:8443 HTTP/1.1\r\n\r\n")?.host, "2001:db8::1", "connect v6")
eq(LanProxy.parseHttp("GET http://example.com/a?b=1 HTTP/1.1\r\nHost: example.com\r\nProxy-Connection: keep-alive\r\n\r\n"),
   LanProxy.HttpRequest(connect: false, host: "example.com", port: 80, forward: "GET /a?b=1 HTTP/1.1\r\nHost: example.com\r\n\r\n"), "plain http")
eq(LanProxy.parseHttp("GET http://203.0.113.4:8081 HTTP/1.1\r\n\r\n")?.forward, "GET / HTTP/1.1\r\n\r\n", "no path")
eq(LanProxy.parseHttp("GET /index.html HTTP/1.1\r\n\r\n"), nil, "origin form refused")
eq(LanProxy.parseHttp("CONNECT host:0 HTTP/1.1\r\n\r\n"), nil, "port 0 refused")
eq(LanProxy.parseHttp("garbage"), nil, "garbage refused")
eq(LanProxy.telegramLink(host: "192.168.1.20", port: 8080), "tg://socks?server=192.168.1.20&port=8080", "tg link")
do {
    // a plain client init (no secret), as Telegram sends it through SOCKS5
    var h = (0..<64).map { UInt8(truncatingIfNeeded: $0 &* 37 &+ 11) }
    let ks = AesCtr(key: Array(h[8..<40]), iv: Array(h[40..<56]))!.transform([UInt8](repeating: 0, count: 64))
    let want: [UInt8] = [0xEE, 0xEE, 0xEE, 0xEE, 0x02, 0x00, 0, 0]
    for i in 0..<8 { h[56 + i] = want[i] ^ ks[56 + i] }
    let parsed = TelegramProxy.parseInit(h, secret: nil)
    eq(parsed?.dc, 2, "plain init dc")
    check(TelegramProxy.parseInit(h, secret: secret) == nil, "plain init needs no secret")
    check(TelegramProxy.buildCiphers(clientPrekeyAndIV: Array(h[8..<56]), secret: nil, relayInit: TelegramProxy.relayInit(proto: 0xEEEE_EEEE, dcIndex: 2)) != nil, "plain ciphers")
}

// TCP DNS framing (RFC 1035 §4.2.2)
do {
    let msg: [UInt8] = [0x12, 0x34, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0, 3, 119, 119, 119, 0, 0, 1, 0, 1]
    let framed = EncryptedDNS.frameTcp(msg)
    eq(framed.count, msg.count + 2, "tcp frame length")
    eq(framed[0], 0, "tcp len hi")
    eq(framed[1], UInt8(msg.count), "tcp len lo")
    let unframed = EncryptedDNS.unframeTcp(framed + [0xAA])
    eq(unframed?.message, msg, "tcp unframe payload")
    eq(unframed?.consumed, framed.count, "tcp unframe consumed")
    check(EncryptedDNS.unframeTcp(Array(framed.prefix(5))) == nil, "tcp unframe truncated")
}

print("core: \(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
