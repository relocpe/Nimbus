import Foundation

// NimbusSupport.swift names Strategy, which lives in the app target.
struct Strategy: Equatable {
    let id: String
    let name: String
}

var failures = 0
func check(_ ok: Bool, _ message: String, line: Int = #line) {
    if !ok { failures += 1; print("FAIL (line \(line)): \(message)") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ message: String, line: Int = #line) {
    if a != b { failures += 1; print("FAIL (line \(line)): \(message): got \(a), expected \(b)") }
}

func run(_ input: String, exclude: Bool = false, files: [String: String] = [:]) -> ListImport.Outcome {
    ListImport.merge(input, exclude: exclude) { files[$0] ?? "" }
}

// routing
let routed = run("example.com\n203.0.113.5\n203.0.113.0/24\n2001:db8::/32\n")
eq(routed.added, 4, "routed added")
eq(routed.skipped, 0, "routed skipped")
eq(routed.files[UserListIO.bypassDomains], "example.com\n", "domains file")
eq(routed.files[UserListIO.bypassIpset], "203.0.113.5\n203.0.113.0/24\n2001:db8::/32\n", "ipset file")
eq(routed.files.count, 2, "only changed files")

let excluded = run("example.com\n203.0.113.5", exclude: true)
check(excluded.files[UserListIO.excludeDomains] != nil && excluded.files[UserListIO.excludeIpset] != nil, "exclude files")
check(excluded.files[UserListIO.bypassDomains] == nil, "bypass untouched")

// comments, blanks, BOM, line endings
let noisy = run("\u{FEFF}# сайты\r\n\r\nexample.com\r\n  # ещё\r\nexample.org # тут\rexample.net\n")
eq(noisy.added, 3, "noisy added")
eq(noisy.skipped, 0, "noisy skipped")
eq(noisy.files[UserListIO.bypassDomains], "example.com\nexample.org\nexample.net\n", "noisy text")

// scheme and path
let urls = run("https://Example.com/a/b?x=1\nhttp://example.org:8080/\nwww.example.net")
eq(urls.files[UserListIO.bypassDomains], "example.com\nexample.org\nwww.example.net\n", "urls")

// invalid and duplicates
let bad = run("example.com\nnot_a_domain!\nlocalhost\n999.1.1.1\n203.0.113.0/33\n")
eq(bad.added, 1, "bad added")
eq(bad.skipped, 4, "bad skipped")
let dupes = run("example.com\nEXAMPLE.com\nhttps://example.com/x\n203.0.113.5\n203.0.113.5")
eq(dupes.added, 2, "dupes added")
eq(dupes.skipped, 3, "dupes skipped")

// entries already in the list
let known = run("example.com\nexample.org\n203.0.113.5", files: [UserListIO.bypassDomains: "# мои\nexample.com\n"])
eq(known.added, 2, "known added")
eq(known.skipped, 1, "known skipped")
eq(known.files[UserListIO.bypassDomains], "# мои\nexample.com\nexample.org\n", "known text")
eq(run("example.com", files: [UserListIO.bypassDomains: "example.com\n"]).files.count, 0, "unchanged not returned")

// separators and message
eq(run("example.com, example.org;example.net 203.0.113.5,203.0.113.0/24").added, 5, "separators")
eq(run("example.com\nexample.org\nnope").message, "Добавлено 2, пропущено 1", "message")
eq(run("\n# только комментарий\n").added, 0, "empty")

if failures > 0 { print("\(failures) failure(s)"); exit(1) }
print("ok")
