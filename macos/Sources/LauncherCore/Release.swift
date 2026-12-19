import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

public struct MacRelease: Equatable, Sendable {
    public let version: String
    public let archive: URL
    public let signature: URL
    public let size: Int
    public let digest: String

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
            let size: Int
            let digest: String?
        }
        let tag_name: String
        let prerelease: Bool
        let draft: Bool
        let assets: [Asset]
    }

    public static func latest(in data: Data, installed: String) throws -> MacRelease? {
        let release = try JSONDecoder().decode(Release.self, from: data)
        let tag = release.tag_name
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard !release.prerelease, !release.draft,
              let current = components(installed), let next = components(version),
              current.lexicographicallyPrecedes(next) else { return nil }
        let base = "https://github.com/YurrAWizaard/DeathlyLauncher/releases/download/\(tag)/"
        func asset(_ name: String) -> Release.Asset? {
            let matches = release.assets.filter { $0.name == name }
            guard matches.count == 1, matches[0].browser_download_url == base + name else { return nil }
            return matches[0]
        }
        let name = "DeathlyLauncher-macOS.zip"
        guard let zip = asset(name), let sig = asset(name + ".sig"),
              (1...536_870_912).contains(zip.size), (1...1024).contains(sig.size),
              let digest = zip.digest, digest.hasPrefix("sha256:"), digest.utf8.count == 71,
              digest.dropFirst(7).allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let url = URL(string: zip.browser_download_url), let signature = URL(string: sig.browser_download_url)
        else { return nil }
        return MacRelease(version: version, archive: url, signature: signature, size: zip.size,
                          digest: String(digest.dropFirst(7)).lowercased())
    }

    private static func components(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } })
        else { return nil }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == 3 ? numbers : nil
    }

    public enum Failure: Error { case invalidDownload, invalidSignature, unavailable }

    static func allowedDelivery(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              url.fragment == nil else { return false }
        return url.host == "release-assets.githubusercontent.com" || url.host == "objects.githubusercontent.com"
    }

    public static func daily(installed: String, defaults: UserDefaults, now: Date = Date(),
                             load: (() async throws -> Data)? = nil) async throws -> MacRelease? {
        let stamp = "launcherUpdateAttempt"
        let cache = "launcherReleaseMetadata"
        if let previous = defaults.object(forKey: stamp) as? Date,
           (0..<86400).contains(now.timeIntervalSince(previous)) {
            guard let data = defaults.data(forKey: cache) else { return nil }
            return try latest(in: data, installed: installed)
        }
        defaults.set(now, forKey: stamp)
        defaults.removeObject(forKey: cache)
        let api = URL(string: "https://api.github.com/repos/YurrAWizaard/DeathlyLauncher/releases/latest")!
        let response: Data
        if let load { response = try await load() }
        else { response = try await fetch(api, limit: 4_194_304, allowDelivery: false) }
        let release = try latest(in: response, installed: installed)
        defaults.set(response, forKey: cache)
        return release
    }

    private static func fetch(_ url: URL, limit: Int, allowDelivery: Bool) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 120
        let session = URLSession(configuration: config, delegate: ReleaseRedirects(allowDelivery), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (file, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let final = http.url, final == url || (allowDelivery && allowedDelivery(final)),
              let count = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              count > 0, count <= limit else { throw Failure.invalidDownload }
        return try Data(contentsOf: file)
    }

    public func verifiedSignature(publicKey: String) async throws -> String {
        #if canImport(CryptoKit)
        guard let rawKey = Data(base64Encoded: publicKey) else { throw Failure.unavailable }
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: rawKey)
        let signatureData = try await Self.fetch(signature, limit: 1024, allowDelivery: true)
        guard let text = String(data: signatureData, encoding: .utf8),
              let signed = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              signed.count == 64 else { throw Failure.invalidSignature }
        let bytes = try await Self.fetch(archive, limit: size, allowDelivery: true)
        try verifyArchive(bytes, signature: signed, key: key)
        return signed.base64EncodedString()
        #else
        throw Failure.unavailable
        #endif
    }

    #if canImport(CryptoKit)
    func verifyArchive(_ bytes: Data, signature signed: Data, key: Curve25519.Signing.PublicKey) throws {
        try verify(bytes, hash: { data in
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }, authentic: { key.isValidSignature(signed, for: $0) })
    }
    #endif

    func verify(_ data: Data, hash: (Data) -> String, authentic: (Data) -> Bool) throws {
        guard data.count == size, hash(data) == digest else { throw Failure.invalidDownload }
        guard authentic(data) else { throw Failure.invalidSignature }
        try Task.checkCancellation()
    }

    public func matchesFeed(url: URL?, version: String, size: UInt64,
                            signature: String?, verified: String) -> Bool {
        url == archive && version == self.version && size == UInt64(self.size)
            && !verified.isEmpty && signature == verified
    }
}

private final class ReleaseRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let allowDelivery: Bool
    init(_ allowDelivery: Bool) { self.allowDelivery = allowDelivery }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard allowDelivery, let url = request.url, MacRelease.allowedDelivery(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
