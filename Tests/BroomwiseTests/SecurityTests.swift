import XCTest
@testable import Broomwise

final class SecurityTests: XCTestCase {
    var home = ""

    override func setUpWithError() throws {
        home = NSTemporaryDirectory() + "broomwise-" + UUID().uuidString
        for d in ["Library/Keychains", "Library/Caches/com.example.app", "Library/Caches/com.apple.thing",
                  "Library/Mobile Documents/x", "Documents/project", ".ssh"] {
            try FileManager.default.createDirectory(atPath: home + "/" + d, withIntermediateDirectories: true)
        }
    }
    override func tearDown() { try? FileManager.default.removeItem(atPath: home) }

    func allowed(_ rel: String) -> Bool { Safety.allowed(URL(fileURLWithPath: home + "/" + rel), home: home) }

    func testOrdinaryItemsAllowed() {
        XCTAssertTrue(allowed("Documents/project"))
        XCTAssertTrue(allowed("Library/Caches/com.example.app"))
    }

    func testProtectedItemsBlocked() {
        for p in ["Documents", ".ssh", ".ssh/id_ed25519", "Library/Caches", "Library/Keychains/login",
                  "library/keychains/login", "Library/Mobile Documents/x", "Library/Caches/com.apple.thing",
                  "Documents/project/../../.ssh/id"] {
            XCTAssertFalse(allowed(p), p)
        }
    }

    func testSymlinkedParentCannotReachProtectedFolder() throws {
        try FileManager.default.createSymbolicLink(atPath: home + "/Documents/link",
                                                   withDestinationPath: home + "/Library/Keychains")
        XCTAssertFalse(allowed("Documents/link/login"))
        XCTAssertTrue(allowed("Documents/link"), "removing the link itself is harmless")
    }

    func testOutsideHomeBlocked() {
        XCTAssertFalse(Safety.allowed(URL(fileURLWithPath: "/etc/hosts"), home: home))
        XCTAssertFalse(Safety.allowed(URL(fileURLWithPath: "/Applications"), home: home))
    }

    func testLeftoverMatching() {
        let m = { AppScanner.matches($0, bundleID: "com.foo.app") }
        XCTAssertTrue(m("com.foo.app.plist"))
        XCTAssertTrue(m("com.foo.app.helper"))
        XCTAssertTrue(m("ABCDE12345.com.foo.app"))
        XCTAssertFalse(m("com.foo.appstore.plist"))
        XCTAssertFalse(AppScanner.matches("com.foo.app.beta", bundleID: "com.foo.app", otherIDs: ["com.foo.app.beta"]))
        XCTAssertFalse(AppScanner.matches("com.google.Chrome", bundleID: "com.google"))
        XCTAssertTrue(AppScanner.matches("md.obsidian.plist", bundleID: "md.obsidian"))
    }

    func testScriptValueIsNotExecuted() {
        let hostile = "x\\\" & (do shell script (character id {105, 100})) --"
        let r = sh("/usr/bin/osascript", StartupScanner.scriptArgs("return item 1 of argv", hostile))
        XCTAssertEqual(r.out, hostile + "\n")
    }

    func testShellQuote() {
        let hostile = "a'; echo pwned; '$(id)"
        XCTAssertEqual(sh("/bin/sh", ["-c", "printf %s " + shellQuote(hostile)]).out, hostile)
    }
}
