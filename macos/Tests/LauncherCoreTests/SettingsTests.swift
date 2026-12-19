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
            "scale", "autoLoginEnabled", "selectedAccountIDs", "installLocations"
        ])
        XCTAssertEqual(document["autoLoginEnabled"] as? Bool, false)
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

    func testLegacySettingsPreserveSelectionsScaleAndPathsRegardlessOfConsent() throws {
        let first = UUID()
        let second = UUID()
        let location = URL(fileURLWithPath: "/Games/Wizard101.app")
        let file = directory.appendingPathComponent("settings.json")
        let store = SettingsStore(directory: directory)
        let legacyOptions: [[String: Any]] = [
            ["autoLoginEnabled": true],
            ["autoLoginEnabled": false, "autoLoginRiskAcknowledged": true, "wizardLoginConsentVersion": 1],
            ["autoLoginEnabled": true, "autoLoginRiskAcknowledged": true, "wizardLoginConsentVersion": 1],
            [:]
        ]
        for options in legacyOptions {
            var document: [String: Any] = [
                "scale": 110,
                "selectedAccountIDs": [first.uuidString, second.uuidString, first.uuidString],
                "installLocations": ["wizardUS": location.absoluteString]
            ]
            document.merge(options) { _, new in new }
            try JSONSerialization.data(withJSONObject: document).write(to: file)
            let settings = try XCTUnwrap(store.load())
            XCTAssertEqual(settings, LauncherSettings(scale: .percent110, selectedAccountIDs: [first, second],
                                                       installLocations: [.wizardUS: location]))
            try store.save(settings)
            let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            XCTAssertEqual(saved["autoLoginEnabled"] as? Bool, false)
            XCTAssertNil(saved["autoLoginRiskAcknowledged"])
            XCTAssertNil(saved["wizardLoginConsentVersion"])
        }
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
