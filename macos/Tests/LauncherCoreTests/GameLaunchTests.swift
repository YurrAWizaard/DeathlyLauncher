import XCTest
@testable import LauncherCore

final class GameLaunchTests: XCTestCase {
    func testOrderedMixedLaunchSkipsDuplicateRunningMissingAndEU() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let requests = LaunchQueue.ordered([b, a, d, UUID(), b, c],
            games: [a: .wizardUS, b: .pirateUS, c: .wizardUS, d: .wizardEU], running: [c])
        XCTAssertEqual(requests.map(\.0), [b, a])
        XCTAssertEqual(requests.map(\.1), [.pirateUS, .wizardUS])
    }

    func testCommandIsAnArgumentArrayWithoutAccountData() throws {
        let root = URL(fileURLWithPath: "/Games (Local)/Support Files")
        XCTAssertNil(GameLaunch(game: .wizardEU, app: root))
        for game in [GameVersion.wizardUS, .pirateUS] {
            let plan = try XCTUnwrap(GameLaunch(game: game, app: root, support: root))
            let guest = "C:\\ProgramData\\KingsIsle Entertainment\\\(game.game)\\Bin"
            XCTAssertEqual(plan.arguments[1], root.path + "/\(game.game)/Bottles/" + (game == .wizardUS ? "wizard101" : "pirate101_64"))
            XCTAssertEqual(plan.arguments[6], guest)
            XCTAssertEqual(plan.arguments[7], "--no-convert")
            XCTAssertEqual(plan.arguments[9], guest + "\\" + (game == .wizardUS ? "WizardGraphicalClient.exe" : "Pirate.exe"))
            XCTAssertEqual(Array(plan.arguments.suffix(5)), ["-L", "login.us.\(game.game.lowercased()).com", "12000", "-A", "English"])
            XCTAssertEqual(plan.bin.lastPathComponent, "Bin")
        }
    }

    func testOnlyExpectedPreloaderHardLinkAndFreshClientMatch() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let plan = try XCTUnwrap(GameLaunch(game: .wizardUS, app: root))
        let folder = plan.runner.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let engine = folder.appendingPathComponent("wine64-preloader")
        try Data().write(to: engine)
        let link = root.appendingPathComponent("winetemp-test/WizardGraphicalClient.exe")
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.linkItem(at: engine, to: link)
        let id = ClientIdentity(pid: 123, birth: 42, image: link, executable: link)
        XCTAssertTrue(id.matches(plan, since: 41))
        let alias = ClientIdentity(pid: 123, birth: 42, image: engine, executable: link)
        XCTAssertTrue(alias.matches(plan, since: 41))
        var registration = Registration()
        XCTAssertEqual(registration.observe([id], wrapperStatus: nil), .waiting)
        XCTAssertEqual(registration.observe([alias], wrapperStatus: nil), .ready)
        XCTAssertFalse(id.matches(plan, since: 43))
        XCTAssertFalse(ClientIdentity(pid: 123, birth: 42, image: link, executable: engine).matches(plan, since: 41))
        try fm.removeItem(at: link)
        try Data().write(to: link)
        XCTAssertFalse(id.matches(plan, since: 41))
    }
}

extension GameLaunchTests {
    func testImmediateExitAndAmbiguousRegistration() {
        let url = URL(fileURLWithPath: "/dummy")
        let first = ClientIdentity(pid: 12, birth: 34, image: url, executable: url)
        let reused = ClientIdentity(pid: 12, birth: 56, image: url, executable: url)
        var registration = Registration()
        XCTAssertEqual(registration.observe([], wrapperStatus: 1), .exited)
        XCTAssertEqual(registration.observe([], wrapperStatus: 0), .waiting)
        XCTAssertEqual(registration.observe([], wrapperStatus: nil), .waiting)
        XCTAssertEqual(registration.observe([first], wrapperStatus: nil), .waiting)
        XCTAssertEqual(registration.observe([], wrapperStatus: 0), .waiting)
        XCTAssertEqual(registration.observe([], wrapperStatus: nil, observedClientTerminated: true), .exited)
        XCTAssertEqual(registration.observe([first, reused], wrapperStatus: nil), .ambiguous)
        XCTAssertEqual(registration.observe([reused], wrapperStatus: nil), .ambiguous)
        XCTAssertEqual(registration.observe([first], wrapperStatus: nil), .ready)
    }

    #if os(macOS)
    func testUnrelatedProcessCannotClaimLaunchMarker() throws {
        let marker = try XCTUnwrap(LaunchMarker())
        let unrelated = try XCTUnwrap(LaunchMarker())
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["2"]
        process.standardInput = marker.endpoint
        try process.run()
        XCTAssertTrue(marker.owns(process.processIdentifier))
        XCTAssertFalse(unrelated.owns(process.processIdentifier))
        process.waitUntilExit()
        XCTAssertFalse(marker.owns(process.processIdentifier))
    }
    #endif
}
