import Foundation
import XCTest
@testable import LauncherCore

final class WizardLoginTests: XCTestCase {
    #if os(macOS)
    func testHelperRunsInMatchingBottleWithOnlyGameProfile() throws {
        for game in [GameVersion.pirateUS, .wizardUS] {
            let plan = try XCTUnwrap(GameLaunch(game: game, app: URL(fileURLWithPath: "/tmp/Game.app")))
            let args = plan.helperArguments(executable: "helper.exe")
            XCTAssertEqual(Array(args.prefix(6)), Array(plan.arguments.prefix(6)))
            XCTAssertEqual(args[6], "C:\\ProgramData\\KingsIsle Entertainment\\\(game.game)")
            XCTAssertEqual(Array(args.suffix(4)), ["--cx-app", "helper.exe", "--", game.rawValue])
        }
    }
    #endif

    func testPacketLengthsAreUTF8AndRejectInvalidValues() throws {
        let packet = try XCTUnwrap(GameLoginPacket.make(username: "é", password: "fake"))
        XCTAssertEqual(Array(packet.prefix(8)), [2, 0, 0, 0, 4, 0, 0, 0])
        XCTAssertEqual(packet.dropFirst(8), Data("éfake".utf8))
        for invalid in ["", "line\nbreak", "\0", "tab\t", String(repeating: "a", count: 513)] {
            XCTAssertNil(GameLoginPacket.make(username: invalid, password: "fake"))
            XCTAssertNil(GameLoginPacket.make(username: "user", password: invalid))
        }
    }
}
