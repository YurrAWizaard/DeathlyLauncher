import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct LauncherSettings: Codable, Equatable, Sendable {
    public var scale: AppScale
    public var autoLoginEnabled: Bool
    public private(set) var autoLoginRiskAcknowledged: Bool
    public var selectedAccountIDs: [UUID] {
        didSet { selectedAccountIDs = Self.uniqueIDs(selectedAccountIDs) }
    }
    public var installLocations: [GameVersion: URL]

    public init(
        scale: AppScale = .system,
        autoLoginEnabled: Bool = false,
        selectedAccountIDs: [UUID] = [],
        installLocations: [GameVersion: URL] = [:]
    ) {
        self.scale = scale
        self.autoLoginEnabled = autoLoginEnabled
        self.autoLoginRiskAcknowledged = false
        self.selectedAccountIDs = Self.uniqueIDs(selectedAccountIDs)
        self.installLocations = installLocations
    }

    private enum CodingKeys: String, CodingKey {
        case scale, autoLoginEnabled, autoLoginRiskAcknowledged, selectedAccountIDs, installLocations, wizardLoginConsentVersion
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        scale = try values.decode(AppScale.self, forKey: .scale)
        autoLoginEnabled = try values.decode(Bool.self, forKey: .autoLoginEnabled)
        autoLoginRiskAcknowledged = try values.decodeIfPresent(Bool.self, forKey: .autoLoginRiskAcknowledged) ?? false
        // Builds through 7 promised never to submit. Their preference is not consent.
        if try values.decodeIfPresent(Int.self, forKey: .wizardLoginConsentVersion) != 1 {
            autoLoginEnabled = false
            autoLoginRiskAcknowledged = false
        }
        selectedAccountIDs = Self.uniqueIDs(try values.decode([UUID].self, forKey: .selectedAccountIDs))
        let locations = try values.decode([String: URL].self, forKey: .installLocations)
        installLocations = [:]
        for (key, url) in locations {
            guard let game = GameVersion(rawValue: key), Self.isLocalInstallLocation(url) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .installLocations, in: values, debugDescription: "Invalid install location."
                )
            }
            installLocations[game] = url
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(scale, forKey: .scale)
        try values.encode(autoLoginEnabled, forKey: .autoLoginEnabled)
        try values.encode(autoLoginRiskAcknowledged, forKey: .autoLoginRiskAcknowledged)
        if autoLoginRiskAcknowledged || autoLoginEnabled {
            try values.encode(1, forKey: .wizardLoginConsentVersion)
        }
        try values.encode(selectedAccountIDs, forKey: .selectedAccountIDs)
        let locations = Dictionary(uniqueKeysWithValues: installLocations.map { ($0.key.rawValue, $0.value) })
        try values.encode(locations, forKey: .installLocations)
    }

    public mutating func setAutoLoginEnabled(_ enabled: Bool, consent: AutoLoginConsent? = nil) throws {
        guard !enabled || autoLoginRiskAcknowledged || consent != nil else {
            throw AccountStoreError.autoLoginConsentRequired
        }
        if enabled { autoLoginRiskAcknowledged = true }
        autoLoginEnabled = enabled
    }

    private static func uniqueIDs(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }

    static func isLocalInstallLocation(_ url: URL) -> Bool {
        guard url.isFileURL, url.baseURL == nil, url.path.hasPrefix("/"),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              !components.percentEncodedPath.contains("%00"),
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil else { return false }
        switch url.host?.lowercased() {
        case nil, "", "localhost": return true
        default: return false
        }
    }
}

public enum SettingsStoreError: Error, Equatable {
    case corrupt
    case readFailed
    case writeFailed
    case invalidInstallLocation
}

public struct SettingsStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var file: URL { directory.appendingPathComponent("settings.json") }

    public func load() throws -> LauncherSettings? {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            throw SettingsStoreError.readFailed
        }
        do {
            return try JSONDecoder().decode(LauncherSettings.self, from: data)
        } catch {
            throw SettingsStoreError.corrupt
        }
    }

    public func save(_ settings: LauncherSettings) throws {
        guard settings.installLocations.values.allSatisfy(LauncherSettings.isLocalInstallLocation) else {
            throw SettingsStoreError.invalidInstallLocation
        }
        let manager = FileManager.default
        let staging = directory.appendingPathComponent(".settings-\(UUID().uuidString)", isDirectory: true)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(settings)
            try manager.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try manager.createDirectory(
                at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
            defer { try? manager.removeItem(at: staging) }
            let stagedFile = staging.appendingPathComponent("settings.json")
            try data.write(to: stagedFile)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stagedFile.path)
            let replaced = stagedFile.withUnsafeFileSystemRepresentation { source in
                file.withUnsafeFileSystemRepresentation { destination -> Int32 in
                    guard let source, let destination else { return -1 }
                    return rename(source, destination)
                }
            }
            guard replaced == 0 else { throw SettingsStoreError.writeFailed }
        } catch {
            throw SettingsStoreError.writeFailed
        }
    }
}
