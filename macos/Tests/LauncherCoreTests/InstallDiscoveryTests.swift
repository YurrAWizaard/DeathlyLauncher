import Foundation
import XCTest
@testable import LauncherCore

final class InstallDiscoveryTests: XCTestCase {
    private var root: URL!
    private let files = FileManager.default

    override func setUpWithError() throws {
        root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try files.removeItem(at: root) }

    private func fixture(_ path: String, name: String = "Wizard101",
                         executable: String = "Fixture") throws -> URL {
        let app = root.appendingPathComponent(path, isDirectory: true)
        let binaries = app.appendingPathComponent("Contents/MacOS")
        try files.createDirectory(at: binaries, withIntermediateDirectories: true)
        let info = ["CFBundlePackageType": "APPL", "CFBundleName": name,
                    "CFBundleIdentifier": "test.invalid", "CFBundleExecutable": executable]
        try PropertyListEncoder().encode(info).write(to: app.appendingPathComponent("Contents/Info.plist"))
        let stub = binaries.appendingPathComponent("Fixture")
        try Data().write(to: stub)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stub.path)
        return app.resolvingSymlinksInPath()
    }

    func testScopeAndScale() {
        XCTAssertEqual(GameVersion.allCases.map(\.label), ["Wizard101 US", "Wizard101 EU", "Pirate101 US"])
        XCTAssertEqual(AppScale.allCases.map(\.label), ["Follow macOS", "90%", "100%", "110%", "125%", "150%"])
    }

    func testNoInstallUnsupportedAndMismatchedGame() throws {
        let detector = InstallDiscovery(roots: [root])
        XCTAssertEqual(detector.status(for: .wizardUS), .notFound)
        let pirate = try fixture("Test.app", name: "Pirate101")
        XCTAssertEqual(detector.status(for: .wizardEU, saved: pirate), .unsupported)
        XCTAssertEqual(detector.status(for: .wizardUS, saved: pirate), .invalidSelection)
        XCTAssertEqual(detector.status(for: .pirateUS), .candidate(pirate))
        XCTAssertEqual(detector.validate(URL(string: "https://example.org/test.app")!, for: .pirateUS), .invalidSelection)
    }

    func testMovedAndMultipleInstallsNeverSilentlyReplaceSelection() throws {
        let detector = InstallDiscovery(roots: [root, root])
        let a = try fixture("A (Test)/Game Copy.app")
        XCTAssertEqual(detector.status(for: .wizardUS), .candidate(a))
        let b = try fixture("B.app")
        XCTAssertEqual(detector.status(for: .wizardUS), .choose([a, b]))
        XCTAssertEqual(InstallDiscovery(roots: []).status(for: .wizardUS, saved: b), .candidate(b))
        try files.removeItem(at: b)
        XCTAssertEqual(detector.status(for: .wizardUS, saved: b), .savedLocationUnavailable(alternatives: [a]))
    }

    func testMalformedBundlesAndNestedHelpers() throws {
        let detector = InstallDiscovery(roots: [root])
        let broken = try fixture("Broken.app")
        try Data("bad".utf8).write(to: broken.appendingPathComponent("Contents/Info.plist"))
        _ = try fixture("Broken.app/Contents/Helper.app")
        _ = try fixture("Traversal.app", executable: "../Fixture")
        let missing = try fixture("Missing.app")
        try files.removeItem(at: missing.appendingPathComponent("Contents/MacOS/Fixture"))
        let external = root.appendingPathComponent("External")
        try Data().write(to: external)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: external.path)
        try files.createSymbolicLink(at: missing.appendingPathComponent("Contents/MacOS/Fixture"), withDestinationURL: external)
        XCTAssertEqual(detector.status(for: .wizardUS), .notFound)
    }
}
