import Foundation
import XCTest
#if canImport(CryptoKit)
import CryptoKit
#endif
@testable import LauncherCore

final class ReleaseTests: XCTestCase {
    let checksum = String(repeating: "a", count: 64)

    func fixture(_ version: String = "1.10.0", root: String = "https://github.com/YurrAWizaard/DeathlyLauncher",
                 names: [String] = ["DeathlyLauncher-Setup.exe", "DeathlyLauncher-macOS.zip", "DeathlyLauncher-macOS.zip.sig"]) throws -> Data {
        let assets: [[String: Any]] = names.map { name in
            ["name": name, "browser_download_url": "\(root)/releases/download/v\(version)/\(name)",
             "size": 3, "digest": "sha256:" + checksum]
        }
        return try JSONSerialization.data(withJSONObject: [
            "tag_name": "v" + version, "assets": assets, "draft": false, "prerelease": false
        ])
    }

    func testOnlyNewerStableVersionWithBothMacAssets() throws {
        let release = try XCTUnwrap(MacRelease.latest(in: fixture(), installed: "1.9.9"))
        XCTAssertEqual(release.version, "1.10.0")
        XCTAssertEqual(release.archive.lastPathComponent, "DeathlyLauncher-macOS.zip")
        for tag in ["1.0.0", "1.9.9", "2.0.0-beta", "2.0.0/other", "latest"] {
            XCTAssertNil(try MacRelease.latest(in: fixture(tag), installed: "1.9.9"))
        }
        for names in [["DeathlyLauncher-Setup.exe"], ["DeathlyLauncher-macOS.zip"], []] {
            XCTAssertNil(try MacRelease.latest(in: fixture(names: names), installed: "1.0.0"))
        }
    }

    func testRepositoryScopeAndRedirectPolicy() throws {
        for root in ["http://github.com/YurrAWizaard/DeathlyLauncher", "https://github.com/other/DeathlyLauncher",
                     "https://github.com.example.org/YurrAWizaard/DeathlyLauncher"] {
            XCTAssertNil(try MacRelease.latest(in: fixture(root: root), installed: "1.0.0"))
        }
        XCTAssertTrue(MacRelease.allowedDelivery(URL(string: "https://release-assets.githubusercontent.com/path")!))
        for url in ["http://objects.githubusercontent.com/path", "https://objects.githubusercontent.com.example.org/path",
                    "https://github.com/other/project", "file:///tmp/test"] {
            XCTAssertFalse(MacRelease.allowedDelivery(URL(string: url)!))
        }
    }

    func testVerificationRequiresAllThreeChecks() throws {
        let release = try XCTUnwrap(MacRelease.latest(in: fixture(), installed: "1.0.0"))
        let bytes = Data([1, 2, 3])
        XCTAssertThrowsError(try release.verify(bytes.dropLast(), hash: { _ in self.checksum }, authentic: { _ in true }))
        XCTAssertThrowsError(try release.verify(bytes, hash: { _ in "wrong" }, authentic: { _ in true }))
        XCTAssertThrowsError(try release.verify(bytes, hash: { _ in self.checksum }, authentic: { _ in false }))
        try release.verify(bytes, hash: { _ in self.checksum }, authentic: { $0 == bytes })
        XCTAssertTrue(release.matchesFeed(url: release.archive, version: release.version, size: 3,
                                          signature: "fixture", verified: "fixture"))
        XCTAssertFalse(release.matchesFeed(url: release.archive, version: release.version, size: 3,
                                           signature: "changed", verified: "fixture"))
        XCTAssertFalse(release.matchesFeed(url: release.archive, version: release.version, size: 2,
                                           signature: "fixture", verified: "fixture"))
    }

    #if canImport(CryptoKit)
    func testRealEd25519AndSHA256() throws {
        let key = Curve25519.Signing.PrivateKey()
        let data = Data("abc".utf8)
        let digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let json = String(decoding: try fixture(), as: UTF8.self).replacingOccurrences(of: checksum, with: digest)
        let release = try XCTUnwrap(MacRelease.latest(in: Data(json.utf8), installed: "1.0.0"))
        let signature = try key.signature(for: data)
        try release.verifyArchive(data, signature: signature, key: key.publicKey)
        XCTAssertThrowsError(try release.verifyArchive(data, signature: signature, key: Curve25519.Signing.PrivateKey().publicKey))
        let changed = Data("abd".utf8)
        XCTAssertThrowsError(try release.verifyArchive(changed, signature: key.signature(for: changed), key: key.publicKey))
    }
    #endif

    func testDailyCheckCachesMetadataAndLimitsFailedAttempts() async throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let now = Date()
        let release = try await MacRelease.daily(installed: "1.0.0", defaults: defaults, now: now) { try self.fixture() }
        let cached = try await MacRelease.daily(installed: "1.0.0", defaults: defaults, now: now.addingTimeInterval(86399)) {
            XCTFail("Fetched twice"); return Data()
        }
        XCTAssertEqual(release, cached)
        do {
            _ = try await MacRelease.daily(installed: "1.0.0", defaults: defaults, now: now.addingTimeInterval(86400)) {
                throw URLError(.networkConnectionLost)
            }
            XCTFail("Expected network error")
        } catch { XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost) }
        let result = try await MacRelease.daily(installed: "1.0.0", defaults: defaults, now: now.addingTimeInterval(86401)) {
            XCTFail("Retried too soon"); return Data()
        }
        XCTAssertNil(result)
    }
}
