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

    public init(service: String = "DeathlyLauncher") {
        self.service = service
    }

    #if canImport(Security)
    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecUseDataProtectionKeychain as String: true,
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
        return value
        #else
        throw KeychainSecretStoreError.unavailable
        #endif
    }

    public func write(_ value: Data, for key: String) throws {
        #if canImport(Security)
        let request = query(key)
        let attributes: [String: Any] = [
            kSecValueData as String: value,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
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
