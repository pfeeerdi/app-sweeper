import Foundation
import XCTest
@testable import SweeperCore

final class ScannerTests: XCTestCase {
    var root: URL!
    var user: URL { root.appendingPathComponent("home/Library") }
    var system: URL { root.appendingPathComponent("Library") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("sweeper-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func make(_ path: String, _ text: String = "x") throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    func makeApp(_ name: String, bundleID: String?, extra: [String: String] = [:]) throws -> URL {
        let app = root.appendingPathComponent("Applications/\(name).app")
        var plist: [String: Any] = ["CFBundleShortVersionString": "1.2.3"]
        if let bundleID { plist["CFBundleIdentifier"] = bundleID }
        for (k, v) in extra { plist[k] = v }
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try make("Applications/\(name).app/Contents/Info.plist", String(decoding: data, as: UTF8.self))
        try make("Applications/\(name).app/Contents/MacOS/\(name)", String(repeating: "b", count: 100))
        return app
    }

    func testLoadReadsInfoPlist() throws {
        let url = try makeApp("Granola", bundleID: "com.granola.app", extra: ["CFBundleExecutable": "GranolaMain"])
        let app = try AppInfo.load(url)
        XCTAssertEqual(app.name, "Granola")
        XCTAssertEqual(app.bundleID, "com.granola.app")
        XCTAssertEqual(app.version, "1.2.3")
        XCTAssertEqual(app.otherNames, ["GranolaMain"])
    }

    func testRefusesNonAppsAndAppleApps() throws {
        let file = try make("notes.txt")
        XCTAssertThrowsError(try AppInfo.load(file)) { XCTAssertEqual($0 as? AppInfo.LoadError, .notAnApp) }
        let safari = try makeApp("Safari", bundleID: "com.apple.Safari")
        XCTAssertThrowsError(try AppInfo.load(safari)) { XCTAssertEqual($0 as? AppInfo.LoadError, .systemApp) }
    }

    func testFindsLeftoversByBundleIDAndName() throws {
        let app = try AppInfo.load(try makeApp("Granola", bundleID: "com.granola.app"))
        let expected = [
            "home/Library/Application Support/Granola",
            "home/Library/Application Support/com.granola.app.ShipIt",
            "home/Library/Caches/com.granola.app",
            "home/Library/Preferences/com.granola.app.plist",
            "home/Library/Preferences/ByHost/com.granola.app.1A2B3C.plist",
            "home/Library/Saved Application State/com.granola.app.savedState",
            "home/Library/Group Containers/ABCDE12345.com.granola.app",
            "home/Library/Logs/Granola",
            "home/Library/HTTPStorages/com.granola.app",
            "home/Library/LaunchAgents/com.granola.app.helper.plist",
            "Library/LaunchDaemons/com.granola.app.daemon.plist",
        ]
        for path in expected { try make(path + "/file") }
        let unrelated = [
            "home/Library/Application Support/Granolax",
            "home/Library/Application Support/Google",
            "home/Library/Caches/com.granola.application",
            "home/Library/Caches/com.other.app",
            "home/Library/Preferences/com.granola.plist",
        ]
        for path in unrelated { try make(path + "/file") }

        let found = LeftoverScanner(userLibrary: user, systemLibrary: system).scan(app)
        XCTAssertEqual(found.first?.reason, .app)
        XCTAssertEqual(found.first?.url, app.url)
        // The scanner lists /private/var/… where the temporary folder is /var/…: compare resolved paths
        let prefix = root.resolvingSymlinksInPath().path + "/"
        let paths = Set(found.dropFirst().map { $0.url.resolvingSymlinksInPath().path.replacingOccurrences(of: prefix, with: "") })
        XCTAssertEqual(paths, Set(expected))
        let byName = found.filter { $0.reason == .name }.map { $0.url.lastPathComponent }
        XCTAssertEqual(Set(byName), ["Granola"])
        XCTAssertTrue(found.first { $0.url.path.hasSuffix("LaunchDaemons/com.granola.app.daemon.plist") }!.system)
        // certain matches before the ones found by name
        let firstName = found.firstIndex { $0.reason == .name }!
        XCTAssertFalse(found[firstName...].contains { $0.reason == .bundleID })
    }

    func testShortAndSharedNamesNeverMatchAlone() throws {
        let app = try AppInfo.load(try makeApp("Arc", bundleID: "company.thebrowser.Browser"))
        let google = try AppInfo.load(try makeApp("Google", bundleID: nil))
        try make("home/Library/Application Support/Arc/file")
        try make("home/Library/Application Support/Google/file")
        let scanner = LeftoverScanner(userLibrary: user, systemLibrary: system)
        XCTAssertEqual(scanner.scan(app).count, 1)
        XCTAssertEqual(scanner.scan(google).count, 1)
    }

    func testNameWithoutSpacesAndExtension() throws {
        let app = try AppInfo.load(try makeApp("App Sweeper Test", bundleID: "io.example.sweeper"))
        try make("home/Library/Application Support/AppSweeperTest/file")
        try make("home/Library/Logs/App Sweeper Test.log")
        let found = LeftoverScanner(userLibrary: user, systemLibrary: system).scan(app).dropFirst().map { $0.url.lastPathComponent }
        XCTAssertEqual(Set(found), ["AppSweeperTest", "App Sweeper Test.log"])
    }

    func testSizesCountFilesInFolders() throws {
        let app = try AppInfo.load(try makeApp("Granola", bundleID: "com.granola.app"))
        try make("home/Library/Caches/com.granola.app/a", String(repeating: "a", count: 5000))
        try make("home/Library/Caches/com.granola.app/sub/b", String(repeating: "b", count: 5000))
        let cache = LeftoverScanner(userLibrary: user, systemLibrary: system).scan(app).first { $0.category == "Caches" }
        XCTAssertGreaterThanOrEqual(cache?.size ?? 0, 10_000)
    }

    func testMissingLibraryFindsOnlyTheApp() throws {
        let app = try AppInfo.load(try makeApp("Granola", bundleID: "com.granola.app"))
        let found = LeftoverScanner(userLibrary: root.appendingPathComponent("nowhere"), systemLibrary: root.appendingPathComponent("none")).scan(app)
        XCTAssertEqual(found.map(\.reason), [.app])
    }
}
