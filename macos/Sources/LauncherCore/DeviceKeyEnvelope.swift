#if os(macOS)
import CryptoKit
import Foundation
import Security

/// The local build lacks provisioned keychain access groups. Its login
/// Keychain record is useful only with this Mac's unlocked Secure Enclave.
struct DeviceSecret: Codable {
    static var available: Bool { SecureEnclave.isAvailable }

    let wrappedKey: Data
    let ephemeralPublicKey: Data
    let ciphertext: Data

    private static func derive(_ hardware: SecureEnclave.P256.KeyAgreement.PrivateKey,
                               _ peer: P256.KeyAgreement.PublicKey,
                               context: Data) throws -> SymmetricKey {
        let secret = try hardware.sharedSecretFromKeyAgreement(with: peer)
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self,
            salt: Data("DeathlyLauncher.local.v1".utf8), sharedInfo: context, outputByteCount: 32)
    }

    static func seal(_ value: Data, context: Data) throws -> Data {
        guard SecureEnclave.isAvailable,
              let policy = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                           .privateKeyUsage, nil)
        else { throw KeychainSecretStoreError.unavailable }
        let hardware = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: policy)
        let peer = P256.KeyAgreement.PrivateKey().publicKey
        let key = try derive(hardware, peer, context: context)
        guard let combined = try AES.GCM.seal(value, using: key, authenticating: context).combined else {
            throw KeychainSecretStoreError.unexpectedResult
        }
        let record = Self(wrappedKey: hardware.dataRepresentation,
                          ephemeralPublicKey: peer.x963Representation, ciphertext: combined)
        return try PropertyListEncoder().encode(record)
    }

    static func open(_ data: Data, context: Data) throws -> Data {
        let record = try PropertyListDecoder().decode(Self.self, from: data)
        let hardware = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: record.wrappedKey)
        let peer = try P256.KeyAgreement.PublicKey(x963Representation: record.ephemeralPublicKey)
        let key = try derive(hardware, peer, context: context)
        return try AES.GCM.open(AES.GCM.SealedBox(combined: record.ciphertext), using: key, authenticating: context)
    }
}
#endif
