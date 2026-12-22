import Foundation
import XCTest
@testable import LauncherCore

final class AccountsTests: XCTestCase {
    private var directory: URL!
    private var secrets: FakeSecretStore!
    private var store: AccountStore!
    private var metadata: URL { directory.appendingPathComponent("accounts.json") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        secrets = FakeSecretStore()
        store = AccountStore(directory: directory, secrets: secrets)
    }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testMetadataAndSelectionsRoundTripWithoutPasswords() throws {
        XCTAssertEqual(try store.load(), [])
        let first = try store.add(displayName: "Raider", username: "wizard", password: "pass-example-1")
        let second = try store.add(displayName: "Captain", username: "pirate", password: "pass-example-2", game: .pirateUS)
        let third = try store.add(displayName: "EU", username: "wizard", password: "pass-example-3", game: .wizardEU)
        let edited = try store.edit(id: first.id, displayName: "RAIDER", username: "wizard2", game: .wizardUS)
        XCTAssertEqual(edited.id, first.id)
        XCTAssertEqual(edited.game, .wizardUS)
        XCTAssertEqual(secrets.readCount, 0)

        let preferences = SettingsStore(directory: directory)
        try preferences.save(LauncherSettings(selectedAccountIDs: [second.id, UUID(), first.id, third.id]))
        let reopened = AccountStore(directory: directory, secrets: secrets)
        let settings = try XCTUnwrap(preferences.load())
        XCTAssertEqual(try reopened.load(), [edited, second, third])
        XCTAssertEqual(secrets.readCount, 0)
        XCTAssertEqual(try reopened.selectedAccounts(in: settings), [second, edited, third])
        XCTAssertEqual(try reopened.revealPassword(for: first.id), "pass-example-1")
        XCTAssertEqual(try reopened.passwordStatus(for: second.id), .available)
        XCTAssertEqual(try reopened.edit(
            id: first.id, displayName: "Raider", username: "wizard2", password: "pass-replacement", game: .wizardEU
        ).game, .wizardEU)
        XCTAssertEqual(try reopened.revealPassword(for: first.id), "pass-replacement")

        let manager = FileManager.default
        XCTAssertEqual(try manager.attributesOfItem(atPath: directory.path)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(try manager.attributesOfItem(atPath: metadata.path)[.posixPermissions] as? Int, 0o600)
        for name in try manager.contentsOfDirectory(atPath: directory.path) {
            let contents = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
            for secret in ["pass-example-1", "pass-example-2", "pass-example-3", "pass-replacement"] {
                XCTAssertFalse(contents.contains(secret))
            }
        }
    }

    func testValidationAndRemoval() throws {
        assertError(.missingDisplayName) {
            _ = try store.add(displayName: " ", username: "player", password: "example")
        }
        assertError(.missingUsername) {
            _ = try store.add(displayName: "Raider", username: "", password: "example")
        }
        assertError(.missingPassword) {
            _ = try store.add(displayName: "Raider", username: "player", password: "")
        }
        let one = try store.add(displayName: "Raider", username: "player", password: "example")
        let two = try store.add(displayName: "Captain", username: "player", password: "example")
        assertError(.duplicateDisplayName) {
            _ = try store.add(displayName: "raider", username: "another", password: "example")
        }
        assertError(.duplicateDisplayName) {
            _ = try store.edit(id: two.id, displayName: "RAIDER", username: "another", game: .wizardEU)
        }
        try store.remove(id: one.id)
        XCTAssertEqual(try store.load(), [two])
        XCTAssertEqual(secrets.count, 1)
        assertError(.accountNotFound) { _ = try store.revealPassword(for: one.id) }
    }

    func testUnavailableSecretsAndMutationFailuresAreTyped() throws {
        let account = try store.add(displayName: "Raider", username: "player", password: "example")
        let original = try Data(contentsOf: metadata)
        let settings = LauncherSettings(selectedAccountIDs: [account.id])

        secrets.failure = .read
        XCTAssertEqual(try store.passwordStatus(for: account.id), .inaccessible)
        XCTAssertEqual(try store.selectedAccounts(in: settings), [])
        assertError(.secretReadFailed) { _ = try store.revealPassword(for: account.id) }

        secrets.failure = .write
        assertError(.secretWriteFailed) {
            _ = try store.edit(id: account.id, displayName: "Changed", username: "player", password: "change", game: .wizardEU)
        }
        assertError(.secretWriteFailed) {
            _ = try store.add(displayName: "Captain", username: "player", password: "change")
        }

        secrets.failure = .remove
        assertError(.secretRemovalFailed) { try store.remove(id: account.id) }
        XCTAssertEqual(try Data(contentsOf: metadata), original)
        XCTAssertEqual(secrets.count, 1)

        secrets.failure = nil
        secrets.clear()
        XCTAssertEqual(try store.passwordStatus(for: account.id), .missing)
        assertError(.missingPassword) { _ = try store.revealPassword(for: account.id) }
        try store.remove(id: account.id)
        XCTAssertTrue(try store.load().isEmpty)
    }

    func testMetadataReplacementFailureRollsBackNewSecret() throws {
        let destination = metadata
        secrets.onWrite = {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        }

        assertError(.metadataWriteFailed) {
            _ = try store.add(displayName: "Raider", username: "player", password: "example")
        }
        XCTAssertEqual(secrets.count, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["accounts.json"])
    }

    func testExistingAccountDefaultsAndCorruptMetadataDoesNotOverwrite() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let legacy: [[String: String]] = [["id": UUID().uuidString, "displayName": "Old", "username": "player"]]
        try JSONSerialization.data(withJSONObject: legacy).write(to: metadata)
        let account = try XCTUnwrap(store.load().first)
        XCTAssertEqual(account.game, .wizardUS)
        XCTAssertFalse(account.autoLoginRefused)

        let corrupt = try JSONSerialization.data(withJSONObject: legacy + legacy)
        try corrupt.write(to: metadata)
        assertError(.corruptMetadata) {
            _ = try store.add(displayName: "New", username: "player", password: "example")
        }
        XCTAssertEqual(try Data(contentsOf: metadata), corrupt)
        XCTAssertEqual(secrets.count, 0)
    }

    func testGameLoginHoldSurvivesRestartAndBlocksRepeatedAttempts() throws {
        let wizard = try store.add(displayName: "Test", username: "fixture", password: "dummy")
        let pirate = try store.add(displayName: "Other", username: "fixture", password: "dummy", game: .pirateUS)
        let eu = try store.add(displayName: "EU", username: "fixture", password: "dummy", game: .wizardEU)
        XCTAssertThrowsError(try store.reserveGameLogin(eu, password: "dummy"))
        for account in [wizard, pirate] {
            let reservation = try store.reserveGameLogin(account, password: "dummy")
            let reopened = AccountStore(directory: directory, secrets: secrets)
            let held = try XCTUnwrap(reopened.load().first { $0.id == account.id })
            XCTAssertTrue(held.autoLoginRefused)
            XCTAssertThrowsError(try reopened.reserveGameLogin(account, password: "dummy"))
            try reopened.confirmGameLogin(account, reservation: reservation)
            XCTAssertEqual(try reopened.load().first { $0.id == account.id }, account)
            _ = try reopened.edit(id: account.id, displayName: account.displayName, username: "changed", game: account.game)
            XCTAssertThrowsError(try reopened.reserveGameLogin(account, password: "dummy"))
        }
    }

    func testDefaultEligibilityAndRefusalPersist() throws {
        let account = try store.add(displayName: "Raider", username: "player", password: "example")
        let other = try store.add(displayName: "Captain", username: "player", password: "example", game: .pirateUS)
        let eu = try store.add(displayName: "EU", username: "player", password: "example", game: .wizardEU)
        XCTAssertTrue(account.permitsAutoLogin)
        XCTAssertTrue(other.permitsAutoLogin)
        XCTAssertFalse(eu.permitsAutoLogin)

        try store.recordAutoLoginRefusal(for: account.id)
        let updated = try store.edit(id: account.id, displayName: "Renamed", username: "player", game: .wizardUS)
        XCTAssertFalse(updated.permitsAutoLogin)
        let reopened = AccountStore(directory: directory, secrets: secrets)
        XCTAssertTrue(try XCTUnwrap(reopened.load().first).autoLoginRefused)
        XCTAssertEqual(secrets.readCount, 0)

        let retried = try reopened.edit(id: account.id, displayName: "Renamed", username: "player",
                                        password: "changed", game: .wizardUS)
        XCTAssertFalse(retried.autoLoginRefused)
        XCTAssertFalse(try XCTUnwrap(reopened.load().first).autoLoginRefused)
    }

    func testChangedCredentialsBlockStaleReservationsAndConfirmations() throws {
        let original = try store.add(displayName: "Raider", username: "player", password: "example")
        let password = try store.revealPassword(for: original)
        let edited = try store.edit(id: original.id, displayName: original.displayName, username: original.username,
                                    password: "example", game: original.game)
        // Even a deliberate re-save of the same password invalidates an earlier attempt.
        assertError(.loginAccountChanged) { _ = try store.revealPassword(for: original) }
        assertError(.loginAccountChanged) { _ = try store.reserveGameLogin(original, password: password) }
        assertError(.loginAccountChanged) { _ = try store.reserveGameLogin(edited, password: "different") }
        let reservation = try store.reserveGameLogin(edited, password: password)
        let replacement = try store.edit(id: edited.id, displayName: edited.displayName, username: edited.username,
                                         password: "replacement", game: edited.game)
        let newReservation = try store.reserveGameLogin(replacement, password: "replacement")
        assertError(.loginAccountChanged) { try store.confirmGameLogin(edited, reservation: reservation) }
        XCTAssertTrue(try XCTUnwrap(store.load().first).autoLoginRefused)
        try store.confirmGameLogin(replacement, reservation: newReservation)
        XCTAssertFalse(try XCTUnwrap(store.load().first).autoLoginRefused)
    }

    func testLoginReservationFailsWhenMetadataCannotBeReplaced() throws {
        let account = try store.add(displayName: "Raider", username: "player", password: "example")
        let original = try Data(contentsOf: metadata)
        let destination = metadata
        secrets.onRead = {
            try FileManager.default.removeItem(at: destination)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        }
        assertError(.metadataWriteFailed) { _ = try store.reserveGameLogin(account, password: "example") }
        secrets.onRead = nil
        try FileManager.default.removeItem(at: metadata)
        try original.write(to: metadata)
        XCTAssertEqual(try store.load(), [account])
    }

    func testLegacyHoldRemainsPaused() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let legacy: [[String: Any]] = [["id": UUID().uuidString, "displayName": "Old", "username": "player", "autoLoginRefused": true]]
        try JSONSerialization.data(withJSONObject: legacy).write(to: metadata)
        let account = try XCTUnwrap(store.load().first)
        XCTAssertFalse(account.permitsAutoLogin)
        assertError(.loginAccountChanged) { _ = try store.revealPassword(for: account) }
        XCTAssertEqual(secrets.readCount, 0)
    }

    private func assertError(
        _ expected: AccountStoreError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () throws -> Void
    ) {
        XCTAssertThrowsError(try operation(), file: file, line: line) { error in
            XCTAssertEqual(error as? AccountStoreError, expected, file: file, line: line)
        }
    }
}

private final class FakeSecretStore: SecretStore, @unchecked Sendable {
    enum Operation: Error { case read, write, remove }

    private var items: [String: Data] = [:]
    private(set) var readCount = 0
    var failure: Operation?
    var onWrite: (() throws -> Void)?
    var onRead: (() throws -> Void)?
    var count: Int { items.count }

    func read(_ key: String) throws -> Data? {
        readCount += 1
        if failure == .read { throw Operation.read }
        try onRead?()
        return items[key]
    }

    func write(_ value: Data, for key: String) throws {
        if failure == .write { throw Operation.write }
        try onWrite?()
        items[key] = value
    }

    func remove(_ key: String) throws {
        if failure == .remove { throw Operation.remove }
        items.removeValue(forKey: key)
    }

    func clear() { items.removeAll() }
}
