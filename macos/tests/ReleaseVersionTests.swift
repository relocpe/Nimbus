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

typealias Release = (tag: String, draft: Bool, prerelease: Bool, hasAsset: Bool)
func release(_ tag: String, draft: Bool = false, prerelease: Bool = false, hasAsset: Bool = true) -> Release {
    (tag: tag, draft: draft, prerelease: prerelease, hasAsset: hasAsset)
}
func picked(_ releases: [Release], installed: String) -> String? {
    ReleaseVersion.pickUpdate(releases, installed: installed).map { releases[$0].tag }
}

check(picked([release("v1.6.0-beta.1", prerelease: true), release("v1.5.0")], installed: "1.5.0") == nil,
      "a stable install is not offered a beta")
check(picked([release("v1.7.0-beta.1", prerelease: true), release("v1.6.0"), release("v1.5.0")], installed: "1.5.0") == "v1.6.0",
      "a newer beta does not hide the stable release")
check(picked([release("v1.6.0"), release("v1.6.0-beta.1", prerelease: true)], installed: "1.6.0-beta.1") == "v1.6.0",
      "a beta install gets the stable release")
check(picked([release("v1.7.0-rc.1", prerelease: true), release("v1.6.2-beta.2", prerelease: true), release("v1.6.1")], installed: "1.5.0") == "v1.6.1",
      "rc and beta releases are skipped")
check(picked([release("v1.7.0-rc.1"), release("v1.6.2-beta.1"), release("v1.6.1-alpha"), release("v1.6.0")], installed: "1.5.0") == "v1.6.0",
      "a suffixed tag is skipped even without the pre-release flag")
check(picked([release("v1.7.0", prerelease: true), release("v1.6.0")], installed: "1.5.0") == "v1.6.0",
      "a pre-release with a plain tag is skipped")
check(picked([release("v1.7.0", draft: true), release("v1.6.1", hasAsset: false), release("v1.6.0")], installed: "1.5.0") == "v1.6.0",
      "drafts and releases without our asset are skipped")
check(picked([release("v1.5.1"), release("v1.6.0"), release("v1.7.0-beta.1", prerelease: true)], installed: "1.5.0") == "v1.6.0",
      "the highest stable version wins, not the newest entry")
check(picked([release("v1.9.13")], installed: "1.9.13") == nil, "up to date returns nothing")
check(picked([release("v1.9.13")], installed: "1.9.12") == "v1.9.13", "a plain vX.Y.Z tag is offered")
check(!ReleaseVersion.isPrereleaseTag("v1.9.13") && ReleaseVersion.isPrereleaseTag("v1.9.14-rc.1"), "suffix detection")

print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
