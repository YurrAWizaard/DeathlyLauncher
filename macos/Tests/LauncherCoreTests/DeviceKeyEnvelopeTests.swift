#if os(macOS)
import Foundation
import Security
import XCTest
@testable import LauncherCore

final class DeviceSecretTests: XCTestCase {
    func testReleaseAndLocalStoresAreSeparate() {
        XCTAssertEqual(KeychainSecretStore.configured(localBuild: false).service, "DeathlyLauncher")
        XCTAssertNotEqual(KeychainSecretStore.configured(localBuild: true).service, KeychainSecretStore().service)
        XCTAssertThrowsError(try DeviceSecret.open(Data("unprotected".utf8), context: Data()))
    }

    func testDeviceBindingAndAuthentication() throws {
        try XCTSkipUnless(DeviceSecret.available, "Requires a Secure Enclave")
        let value = Data(UUID().uuidString.utf8)
        let context = Data("test/account-a".utf8)
        let encoded = try DeviceSecret.seal(value, context: context)
        XCTAssertNil(encoded.range(of: value))
        XCTAssertTrue(try DeviceSecret.open(encoded, context: context) == value)
        XCTAssertThrowsError(try DeviceSecret.open(encoded, context: Data("test/account-b".utf8)))
        let record = try PropertyListDecoder().decode(DeviceSecret.self, from: encoded)
        var altered = record.ciphertext
        altered[0] ^= 1
        let modified = DeviceSecret(wrappedKey: record.wrappedKey,
                                    ephemeralPublicKey: record.ephemeralPublicKey, ciphertext: altered)
        let invalid = try PropertyListEncoder().encode(modified)
        XCTAssertThrowsError(try DeviceSecret.open(invalid, context: context))
    }

    func testDummyLoginKeychainRoundTrip() throws {
        try XCTSkipUnless(DeviceSecret.available, "Requires a Secure Enclave")
        let service = "com.deathlylauncher.tests." + UUID().uuidString
        let store = KeychainSecretStore(localService: service)
        let key = "dummy"
        let value = Data(UUID().uuidString.utf8)
        XCTAssertNil(try store.read(key))
        try store.write(value, for: key)
        defer { try? store.remove(key) }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: key, kSecUseDataProtectionKeychain as String: false,
            kSecAttrSynchronizable as String: false, kSecReturnData as String: true
        ]
        var result: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &result), errSecSuccess)
        let record = try XCTUnwrap(result as? Data)
        XCTAssertNil(record.range(of: value))
        XCTAssertTrue(try KeychainSecretStore(localService: service).read(key) == value)
        let replacement = Data(UUID().uuidString.utf8)
        try store.write(replacement, for: key)
        XCTAssertTrue(try store.read(key) == replacement)
        try store.remove(key)
        XCTAssertNil(try store.read(key))
    }
}
#endif
