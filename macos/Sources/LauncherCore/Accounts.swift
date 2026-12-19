import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct Account: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let displayName: String
    public let username: String
    public let game: GameVersion
    public let autoLoginRefused: Bool
    fileprivate let credentialRevision: UUID?
    fileprivate let loginReservation: UUID?

    fileprivate init(
        id: UUID = UUID(),
        displayName: String,
        username: String,
        game: GameVersion,
        autoLoginRefused: Bool = false,
        credentialRevision: UUID? = UUID(),
        loginReservation: UUID? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.username = username
        self.game = game
        self.autoLoginRefused = autoLoginRefused
        self.credentialRevision = credentialRevision
        self.loginReservation = loginReservation
    }

    private enum CodingKeys: String, CodingKey {
        case id, displayName, username, game, autoLoginRefused, credentialRevision, loginReservation
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        displayName = try values.decode(String.self, forKey: .displayName)
        username = try values.decode(String.self, forKey: .username)
        game = try values.decodeIfPresent(GameVersion.self, forKey: .game) ?? .wizardUS
        autoLoginRefused = try values.decodeIfPresent(Bool.self, forKey: .autoLoginRefused) ?? false
        credentialRevision = try values.decodeIfPresent(UUID.self, forKey: .credentialRevision)
        loginReservation = try values.decodeIfPresent(UUID.self, forKey: .loginReservation)
    }

    public var permitsAutoLogin: Bool {
        game.hasOfficialMacClient && !autoLoginRefused
    }
}

public enum AccountPasswordStatus: Equatable, Sendable {
    case available
    case missing
    case inaccessible
}

public enum AccountStoreError: Error, Equatable {
    case missingDisplayName
    case missingUsername
    case missingPassword
    case duplicateDisplayName
    case accountNotFound
    case corruptMetadata
    case metadataReadFailed
    case metadataWriteFailed
    case secretReadFailed
    case secretWriteFailed
    case secretRemovalFailed
    case secretRollbackFailed
    case loginAccountChanged
}

public struct AccountStore: Sendable {
    private static let lock = NSLock()

    public let directory: URL
    private let secrets: any SecretStore
    private var file: URL { directory.appendingPathComponent("accounts.json") }

    public init(directory: URL, secrets: any SecretStore = KeychainSecretStore()) {
        self.directory = directory
        self.secrets = secrets
    }

    public func load() throws -> [Account] {
        try Self.lock.withLock { try readMetadata() }
    }

    public func selectedAccounts(in settings: LauncherSettings) throws -> [Account] {
        try Self.lock.withLock {
            let byID = Dictionary(uniqueKeysWithValues: try readMetadata().map { ($0.id, $0) })
            return settings.selectedAccountIDs.compactMap { id in
                guard let account = byID[id], (try? readPassword(id: id)) != nil else { return nil }
                return account
            }
        }
    }

    @discardableResult
    public func add(
        displayName: String, username: String, password: String, game: GameVersion = .wizardUS
    ) throws -> Account {
        try Self.lock.withLock {
            var accounts = try readMetadata()
            let account = Account(displayName: displayName, username: username, game: game)
            try validate(account, among: accounts)
            guard !password.isEmpty else { throw AccountStoreError.missingPassword }
            accounts.append(account)
            try save(accounts, updatingSecretFor: account.id, from: nil, to: Data(password.utf8))
            return account
        }
    }

    @discardableResult
    public func edit(
        id: UUID, displayName: String, username: String, password: String = "", game: GameVersion
    ) throws -> Account {
        try Self.lock.withLock {
            var accounts = try readMetadata()
            let index = try accountIndex(id, in: accounts)
            // Saving a new password is the deliberate way to retry automatic
            // sign-in after a refused or unconfirmed attempt.
            let account = Account(
                id: id, displayName: displayName, username: username, game: game,
                autoLoginRefused: password.isEmpty ? accounts[index].autoLoginRefused : false,
                credentialRevision: password.isEmpty ? accounts[index].credentialRevision : UUID(),
                loginReservation: password.isEmpty ? accounts[index].loginReservation : nil
            )
            try validate(account, among: accounts)
            accounts[index] = account
            if password.isEmpty {
                try saveMetadata(accounts)
            } else {
                try save(accounts, updatingSecretFor: id, from: try readSecret(id), to: Data(password.utf8))
            }
            return account
        }
    }

    public func remove(id: UUID) throws {
        try Self.lock.withLock {
            var accounts = try readMetadata()
            accounts.remove(at: try accountIndex(id, in: accounts))
            try save(accounts, updatingSecretFor: id, from: try readSecret(id), to: nil)
        }
    }

    public func passwordStatus(for id: UUID) throws -> AccountPasswordStatus {
        try Self.lock.withLock {
            _ = try accountIndex(id, in: readMetadata())
            do {
                _ = try readPassword(id: id)
                return .available
            } catch AccountStoreError.missingPassword {
                return .missing
            } catch {
                return .inaccessible
            }
        }
    }

    public func revealPassword(for id: UUID) throws -> String {
        try Self.lock.withLock {
            _ = try accountIndex(id, in: readMetadata())
            return try readPassword(id: id)
        }
    }

    public func recordAutoLoginRefusal(for id: UUID) throws {
        try Self.lock.withLock {
            var accounts = try readMetadata()
            let index = try accountIndex(id, in: accounts)
            let current = accounts[index]
            guard !current.autoLoginRefused else { return }
            accounts[index] = Account(
                id: id, displayName: current.displayName, username: current.username,
                game: current.game, autoLoginRefused: true, credentialRevision: current.credentialRevision
            )
            try saveMetadata(accounts)
        }
    }

    // The account may have changed while waiting for the client to become ready.
    public func revealPassword(for account: Account) throws -> String {
        try Self.lock.withLock {
            let accounts = try readMetadata()
            let index = try accountIndex(account.id, in: accounts)
            guard accounts[index] == account, account.game.hasOfficialMacClient, !account.autoLoginRefused else {
                throw AccountStoreError.loginAccountChanged
            }
            return try readPassword(id: account.id)
        }
    }

    // Persist a one-attempt stop before handing any bytes to the verified form.
    // A crash, warning, timeout or ambiguous response leaves it in place.
    func reserveGameLogin(_ account: Account, password: String) throws -> UUID {
        try Self.lock.withLock {
            var accounts = try readMetadata()
            let index = try accountIndex(account.id, in: accounts)
            guard accounts[index] == account, account.game.hasOfficialMacClient, !account.autoLoginRefused,
                  try readSecret(account.id) == Data(password.utf8), !password.isEmpty else {
                throw AccountStoreError.loginAccountChanged
            }
            let reservation = UUID()
            accounts[index] = Account(
                id: account.id, displayName: account.displayName, username: account.username,
                game: account.game, autoLoginRefused: true, credentialRevision: account.credentialRevision,
                loginReservation: reservation
            )
            try saveMetadata(accounts)
            return reservation
        }
    }

    func confirmGameLogin(_ account: Account, reservation: UUID) throws {
        try Self.lock.withLock {
            var accounts = try readMetadata()
            let index = try accountIndex(account.id, in: accounts)
            let current = accounts[index]
            guard current.autoLoginRefused, current.loginReservation == reservation,
                  current.game == account.game, current.username == account.username,
                  current.credentialRevision == account.credentialRevision else {
                throw AccountStoreError.loginAccountChanged
            }
            accounts[index] = Account(
                id: current.id, displayName: current.displayName, username: current.username,
                game: current.game, credentialRevision: current.credentialRevision
            )
            try saveMetadata(accounts)
        }
    }

    private func accountIndex(_ id: UUID, in accounts: [Account]) throws -> Int {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else {
            throw AccountStoreError.accountNotFound
        }
        return index
    }

    private func validate(_ account: Account, among accounts: [Account]) throws {
        guard !account.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AccountStoreError.missingDisplayName
        }
        guard !account.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AccountStoreError.missingUsername
        }
        guard !accounts.contains(where: {
            $0.id != account.id && $0.displayName.caseInsensitiveCompare(account.displayName) == .orderedSame
        }) else { throw AccountStoreError.duplicateDisplayName }
    }

    private func readMetadata() throws -> [Account] {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        } catch {
            throw AccountStoreError.metadataReadFailed
        }

        do {
            let accounts = try JSONDecoder().decode([Account].self, from: data)
            guard Set(accounts.map(\.id)).count == accounts.count else {
                throw AccountStoreError.corruptMetadata
            }
            return accounts
        } catch {
            throw AccountStoreError.corruptMetadata
        }
    }

    private func key(for id: UUID) -> String { "accounts/\(id.uuidString)" }

    private func readSecret(_ id: UUID) throws -> Data? {
        do {
            return try secrets.read(key(for: id))
        } catch {
            throw AccountStoreError.secretReadFailed
        }
    }

    private func readPassword(id: UUID) throws -> String {
        guard let data = try readSecret(id), !data.isEmpty else {
            throw AccountStoreError.missingPassword
        }
        guard let password = String(data: data, encoding: .utf8) else {
            throw AccountStoreError.secretReadFailed
        }
        return password
    }

    private func writeSecret(_ value: Data?, for id: UUID) throws {
        if let value {
            do {
                try secrets.write(value, for: key(for: id))
            } catch {
                throw AccountStoreError.secretWriteFailed
            }
        } else {
            do {
                try secrets.remove(key(for: id))
            } catch {
                throw AccountStoreError.secretRemovalFailed
            }
        }
    }

    private func save(_ accounts: [Account], updatingSecretFor id: UUID, from old: Data?, to new: Data?) throws {
        try saveMetadata(accounts, beforeReplace: {
            try writeSecret(new, for: id)
        }, onReplaceFailure: {
            do {
                try writeSecret(old, for: id)
            } catch {
                throw AccountStoreError.secretRollbackFailed
            }
        })
    }

    private func saveMetadata(
        _ accounts: [Account],
        beforeReplace: () throws -> Void = {},
        onReplaceFailure: () throws -> Void = {}
    ) throws {
        let manager = FileManager.default
        let staging = directory.appendingPathComponent(".accounts-\(UUID().uuidString)", isDirectory: true)
        let stagedFile = staging.appendingPathComponent("accounts.json")
        defer { try? manager.removeItem(at: staging) }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(accounts)
            try manager.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try manager.createDirectory(
                at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
            try data.write(to: stagedFile)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stagedFile.path)
        } catch {
            throw AccountStoreError.metadataWriteFailed
        }

        try beforeReplace()
        let status = stagedFile.withUnsafeFileSystemRepresentation { source in
            file.withUnsafeFileSystemRepresentation { destination -> Int32 in
                guard let source, let destination else { return -1 }
                return rename(source, destination)
            }
        }
        guard status == 0 else {
            try onReplaceFailure()
            throw AccountStoreError.metadataWriteFailed
        }
    }
}
