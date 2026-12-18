import Foundation
import XCTest
@testable import LauncherCore

final class WizardLoginTests: XCTestCase {
    func testCooperativeStartupOnlyOnce() {
        var startup = WizardStartup()
        XCTAssertEqual(startup.advance(active: false, launcherFront: true, helperWaiting: true), .handoff)
        XCTAssertEqual(startup.advance(active: false, launcherFront: true, helperWaiting: true), .wait)
        XCTAssertEqual(startup.advance(active: true, launcherFront: false, helperWaiting: true), .ready)
        XCTAssertEqual(startup.advance(active: false, launcherFront: true, helperWaiting: true), .stop)
    }

    func testStartupNeverTakesFocusFromAnotherAppOrResumesAfterStop() {
        for waiting in [true, false] {
            var startup = WizardStartup()
            XCTAssertEqual(startup.advance(active: false, launcherFront: !waiting, helperWaiting: waiting), .stop)
            XCTAssertEqual(startup.advance(active: true, launcherFront: false, helperWaiting: true), .stop)
        }
    }

    func testStalePreferenceDoesNotAuthorizeSubmission() throws {
        let raw = Data(#"{"scale":0,"selectedAccountIDs":[],"installLocations":{},"autoLoginEnabled":true,"autoLoginRiskAcknowledged":true}"#.utf8)
        var settings = try JSONDecoder().decode(LauncherSettings.self, from: raw)
        XCTAssertFalse(settings.autoLoginEnabled)
        XCTAssertFalse(settings.autoLoginRiskAcknowledged)
        XCTAssertThrowsError(try settings.setAutoLoginEnabled(true))
        try settings.setAutoLoginEnabled(true, consent: .acceptedAccountRisk)
        XCTAssertEqual(try JSONDecoder().decode(LauncherSettings.self, from: JSONEncoder().encode(settings)), settings)
    }

    func testPacketLengthsAreUTF8AndRejectInvalidValues() throws {
        let packet = try XCTUnwrap(WizardLoginPacket.make(username: "é", password: "fake"))
        XCTAssertEqual(Array(packet.prefix(8)), [2, 0, 0, 0, 4, 0, 0, 0])
        XCTAssertEqual(packet.dropFirst(8), Data("éfake".utf8))
        for invalid in ["", "line\nbreak", "\0", "tab\t", String(repeating: "a", count: 513)] {
            XCTAssertNil(WizardLoginPacket.make(username: invalid, password: "fake"))
            XCTAssertNil(WizardLoginPacket.make(username: "user", password: invalid))
        }
    }
}
