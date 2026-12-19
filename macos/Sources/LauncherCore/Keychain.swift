import Foundation
#if canImport(Security)
import Security
#endif

public protocol SecretStore: Sendable {
    func read(_ key: String) throws -> Data?
    func write(_ value: Data, for key: String) throws
    func remove(_ key: String) throws
}

public enum KeychainSecretStoreError: Error, Equatable {
    case unavailable
    case unexpectedResult
    case operationFailed(Int32)
}

public struct KeychainSecretStore: SecretStore {
    public let service: String

    private let local: Bool

    public init(service: String = "DeathlyLauncher") {
        local = false
        self.service = service
    }

    #if os(macOS)
    public static func forApplication() -> Self {
        configured(localBuild: Bundle.main.object(forInfoDictionaryKey: "DLUseLocalDeviceKeychain") as? Bool == true)
    }

    static func configured(localBuild: Bool) -> Self {
        // A failed read or write never switches backends.
        if localBuild {
            return Self(localService: "com.deathlylauncher.macos.local.v1")
        }
        return Self()
    }

    init(localService: String) {
        local = true
        service = localService
    }

    public var supportsPasswordStorage: Bool { !local || DeviceSecret.available }

    private func context(_ key: String) -> Data {
        Data((service + "\0" + key).utf8)
    }
    #endif

    #if canImport(Security)
    private static func protectedAttributes(_ value: Data) -> [String: Any] {
        [kSecValueData as String: value,
         kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
    }

    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecUseDataProtectionKeychain as String: !local,
            kSecAttrSynchronizable as String: false
        ]
    }
    #endif

    public func read(_ key: String) throws -> Data? {
        #if canImport(Security)
        var request = query(key)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainSecretStoreError.operationFailed(status) }
        guard let value = item as? Data else { throw KeychainSecretStoreError.unexpectedResult }
        #if os(macOS)
        if local { return try DeviceSecret.open(value, context: context(key)) }
        #endif
        return value
        #else
        throw KeychainSecretStoreError.unavailable
        #endif
    }

    public func write(_ value: Data, for key: String) throws {
        #if canImport(Security)
        let request = query(key)
        let attributes: [String: Any]
        #if os(macOS)
        if local {
            attributes = [kSecValueData as String: try DeviceSecret.seal(value, context: context(key))]
        } else {
            attributes = Self.protectedAttributes(value)
        }
        #else
        attributes = Self.protectedAttributes(value)
        #endif
        let item = request.merging(attributes) { _, replacement in replacement }
        let result = SecItemAdd(item as CFDictionary, nil)
        let status = result == errSecDuplicateItem
            ? SecItemUpdate(request as CFDictionary, attributes as CFDictionary)
            : result
        guard status == errSecSuccess else { throw KeychainSecretStoreError.operationFailed(status) }
        #else
        throw KeychainSecretStoreError.unavailable
        #endif
    }

    public func remove(_ key: String) throws {
        #if canImport(Security)
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainSecretStoreError.operationFailed(status)
        }
        #else
        throw KeychainSecretStoreError.unavailable
        #endif
    }
}
