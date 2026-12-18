import Foundation
import XCTest
@testable import LauncherCore

final class SettingsTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testDefaultsAndMissingSettings() throws {
        let settings = LauncherSettings()
        XCTAssertEqual(settings.scale, .system)
        XCTAssertFalse(settings.autoLoginEnabled)
        XCTAssertFalse(settings.autoLoginRiskAcknowledged)
        XCTAssertTrue(settings.selectedAccountIDs.isEmpty)
        XCTAssertTrue(settings.installLocations.isEmpty)
        XCTAssertNil(try SettingsStore(directory: directory).load())
    }

    func testRoundTripNormalizesSelectionsAndReplacesSettingsPrivately() throws {
        let first = UUID()
        let second = UUID()
        let third = UUID()
        let storeDirectory = directory.appendingPathComponent("data", isDirectory: true)
        let store = SettingsStore(directory: storeDirectory)
        var settings = LauncherSettings(
            scale: .percent125,
            autoLoginEnabled: true,
            selectedAccountIDs: [first, second, first],
            installLocations: [.wizardUS: URL(fileURLWithPath: "/Games/Wizard's Édition.app")]
        )
        XCTAssertEqual(settings.selectedAccountIDs, [first, second])
        try store.save(settings)
        XCTAssertEqual(try store.load(), settings)

        settings.selectedAccountIDs.append(contentsOf: [third, second])
        settings.installLocations[.pirateUS] = URL(fileURLWithPath: "/Games/Pirate101.app")
        try store.save(settings)
        XCTAssertEqual(settings.selectedAccountIDs, [first, second, third])
        XCTAssertEqual(try store.load(), settings)

        let file = storeDirectory.appendingPathComponent("settings.json")
        let manager = FileManager.default
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: storeDirectory.path), ["settings.json"])
        XCTAssertEqual(try manager.attributesOfItem(atPath: storeDirectory.path)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        let document = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(Set(document.keys), [
            "scale", "autoLoginEnabled", "autoLoginRiskAcknowledged", "wizardLoginConsentVersion", "selectedAccountIDs", "installLocations"
        ])
    }

    func testCorruptFileSurvivesReadAndInvalidSave() throws {
        let store = SettingsStore(directory: directory)
        let file = directory.appendingPathComponent("settings.json")
        let malformed = Data("broken settings".utf8)
        try malformed.write(to: file)
        XCTAssertThrowsError(try store.load()) {
            XCTAssertEqual($0 as? SettingsStoreError, .corrupt)
        }
        var invalid = LauncherSettings()
        invalid.installLocations[.wizardEU] = URL(string: "https://example.invalid")
        XCTAssertThrowsError(try store.save(invalid)) {
            XCTAssertEqual($0 as? SettingsStoreError, .invalidInstallLocation)
        }
        XCTAssertEqual(try Data(contentsOf: file), malformed)
    }

    func testLoadDeduplicatesSavedSelections() throws {
        let first = UUID()
        let second = UUID()
        let file = directory.appendingPathComponent("settings.json")
        let data = try JSONSerialization.data(withJSONObject: [
            "scale": 110,
            "autoLoginEnabled": true,
            "selectedAccountIDs": [first.uuidString, second.uuidString, first.uuidString],
            "installLocations": [:]
        ])
        try data.write(to: file)
        let settings = try XCTUnwrap(SettingsStore(directory: directory).load())
        XCTAssertEqual(settings.selectedAccountIDs, [first, second])
        XCTAssertFalse(settings.autoLoginEnabled)
        XCTAssertFalse(settings.autoLoginRiskAcknowledged)
    }

    func testCredentialAndRemoteInstallLocationsAreRejected() throws {
        let store = SettingsStore(directory: directory)
        try store.save(LauncherSettings())
        let file = directory.appendingPathComponent("settings.json")
        let original = try Data(contentsOf: file)
        for location in [
            "file://user:secret@localhost/Games/Wizard101.app",
            "file:///Games/Wizard101.app?token=secret",
            "file:///Games/Wizard101.app#secret",
            "file://other-host/Games/Wizard101.app",
            "file:///Games/Wizard%00101.app"
        ] {
            let url = try XCTUnwrap(URL(string: location))
            let settings = LauncherSettings(installLocations: [.wizardUS: url])
            XCTAssertThrowsError(try store.save(settings)) {
                XCTAssertEqual($0 as? SettingsStoreError, .invalidInstallLocation)
            }
        }
        XCTAssertEqual(try Data(contentsOf: file), original)
    }
}
