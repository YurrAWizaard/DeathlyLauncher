import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

public enum DiscordMembership: Equatable, Sendable {
    case member
    case notMember
    case unknown
}

public enum GoldRecheckResult: Equatable, Sendable {
    case skipped
    case member
    case notMember
    case revoked
    case unknown
}

public struct GoldMembershipState: Codable, Equatable, Sendable {
    public let checkedAt: Date
}

public enum DiscordGoldError: Error, Equatable, Sendable {
    case busy
    case callbackFailed
    case challengeUnavailable
    case transportFailed
    case tokenRejected(status: Int)
    case invalidTokenResponse
    case storageFailed
}

public actor DiscordGoldService {
    public typealias Callback = @Sendable (URL, String) async throws -> String
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)
    public typealias Challenge = @Sendable (String) throws -> String

    public static let callbackPort: UInt16 = 47813
    public static let callbackPath = "/deathly-gold"
    public static let callbackURL = URL(string: "http://localhost:\(callbackPort)\(callbackPath)")!
    public static let recheckInterval: TimeInterval = 7 * 24 * 60 * 60

    private static let clientID = "1570876492827594873"
    private static let authorizationURL = URL(string: "https://discord.com/oauth2/authorize")!
    private static let tokenURL = URL(string: "https://discord.com/api/oauth2/token")!
    private static let memberURL = URL(string: "https://discord.com/api/v10/users/@me/guilds/1308128592432988222/member")!
    private static let refreshKey = "discord.gold.refresh"

    private let directory: URL
    private let secrets: SecretStore
    private let callback: Callback
    private let clock: @Sendable () -> Date
    private let challenge: Challenge
    private let transport: Transport
    private var operationInProgress = false
    private var lockedInMemory = false

    public init(
        directory: URL,
        secrets: SecretStore = KeychainSecretStore(),
        callback: Callback? = nil,
        clock: @escaping @Sendable () -> Date = { Date() },
        challenge: Challenge? = nil,
        transport: Transport? = nil
    ) {
        self.directory = directory
        self.secrets = secrets
        self.callback = callback ?? { url, state in
            #if canImport(AppKit)
            return try await DiscordCallback().authorize(url, state: state)
            #else
            throw DiscordCallbackError.browserUnavailable
            #endif
        }
        self.clock = clock
        self.challenge = challenge ?? { try Self.pkceChallenge(for: $0) }
        self.transport = transport ?? { try await Self.send($0) }
    }

    private var stateURL: URL { directory.appendingPathComponent("gold.json") }

    public func state() throws -> GoldMembershipState? {
        guard !lockedInMemory, let state = try loadState(), try loadRefreshToken() != nil else { return nil }
        return state
    }

    public func signIn() async throws -> DiscordMembership {
        guard !operationInProgress else { throw DiscordGoldError.busy }
        operationInProgress = true
        defer { operationInProgress = false }

        let verifier = Self.randomToken(byteCount: 48)
        let state = Self.randomToken(byteCount: 32)
        let code = try await authorizationCode(verifier: verifier, state: state)
        try Task.checkCancellation()
        let (body, status) = try await tokenRequest([
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", Self.callbackURL.absoluteString),
            ("code_verifier", verifier)
        ])
        guard status == 200 else { throw DiscordGoldError.tokenRejected(status: status) }
        let tokens = try decodeTokens(body)
        guard let access = tokens.accessToken, !access.isEmpty else { throw DiscordGoldError.invalidTokenResponse }
        let result = try await membership(accessToken: access)
        try Task.checkCancellation()
        if result == .member {
            try recordSignIn(refreshToken: tokens.refreshToken)
        }
        return result
    }

    public func recheck() async throws -> GoldRecheckResult {
        guard !operationInProgress else { throw DiscordGoldError.busy }
        operationInProgress = true
        defer { operationInProgress = false }

        guard !lockedInMemory, let state = try loadState(),
              clock().timeIntervalSince(state.checkedAt) >= Self.recheckInterval,
              let refresh = try loadRefreshToken() else { return .skipped }
        try Task.checkCancellation()
        let body: Data
        let status: Int
        do {
            (body, status) = try await tokenRequest([
                ("grant_type", "refresh_token"), ("refresh_token", refresh)
            ])
        } catch DiscordGoldError.transportFailed {
            return .unknown
        }

        switch status {
        case 400, 401:
            try clearState()
            return .revoked
        case 200:
            guard let tokens = try? decodeTokens(body) else { return .unknown }
            // Save the rotated credential even if membership cannot be checked this time.
            try saveRefreshToken(tokens.refreshToken)
            guard let access = tokens.accessToken, !access.isEmpty else { return .unknown }
            switch try await membership(accessToken: access) {
            case .member:
                try saveState(GoldMembershipState(checkedAt: clock()))
                return .member
            case .notMember:
                try clearState()
                return .notMember
            case .unknown:
                return .unknown
            }
        default:
            return .unknown
        }
    }

    public func disconnect() throws {
        guard !operationInProgress else { throw DiscordGoldError.busy }
        try clearState()
    }

    public static func pkceChallenge(for verifier: String) throws -> String {
        #if canImport(CryptoKit)
        return base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        #else
        throw DiscordGoldError.challengeUnavailable
        #endif
    }

    private func authorizationCode(verifier: String, state: String) async throws -> String {
        let hashedVerifier: String
        do {
            hashedVerifier = try challenge(verifier)
        } catch {
            throw DiscordGoldError.challengeUnavailable
        }
        var components = URLComponents(url: Self.authorizationURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "scope", value: "guilds.members.read"),
            URLQueryItem(name: "redirect_uri", value: Self.callbackURL.absoluteString),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: hashedVerifier),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        guard let url = components.url else { throw DiscordGoldError.challengeUnavailable }
        do {
            let code = try await callback(url, state)
            guard !code.isEmpty else { throw DiscordGoldError.callbackFailed }
            return code
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as DiscordCallbackError {
            throw error
        } catch {
            throw DiscordGoldError.callbackFailed
        }
    }

    private func tokenRequest(_ fields: [(String, String)]) async throws -> (Data, Int) {
        var request = Self.request(Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let formFields = [("client_id", Self.clientID)] + fields
        let body = formFields.map { "\(Self.formEncode($0.0))=\(Self.formEncode($0.1))" }.joined(separator: "&")
        request.httpBody = Data(body.utf8)
        return try await run(request)
    }

    private func membership(accessToken: String) async throws -> DiscordMembership {
        try Task.checkCancellation()
        var request = Self.request(Self.memberURL)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let status: Int
        do {
            (_, status) = try await run(request)
        } catch DiscordGoldError.transportFailed {
            return .unknown
        }
        switch status {
        case 200: return .member
        case 404: return .notMember
        default: return .unknown
        }
    }

    private func run(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            return try await transport(request)
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw CancellationError() }
            throw DiscordGoldError.transportFailed
        }
    }

    private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("DeathlyLauncher (https://discord.gg/deathlywizards, 1.0)", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func send(_ request: URLRequest) async throws -> (Data, Int) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 15
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration, delegate: DiscordRedirectGuard(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw DiscordGoldError.transportFailed }
        return (data, response.statusCode)
    }

    private struct Tokens: Decodable {
        let accessToken: String?
        let refreshToken: String

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
        }
    }

    private func decodeTokens(_ data: Data) throws -> Tokens {
        guard let tokens = try? JSONDecoder().decode(Tokens.self, from: data),
              !tokens.refreshToken.isEmpty else { throw DiscordGoldError.invalidTokenResponse }
        return tokens
    }

    private func loadState() throws -> GoldMembershipState? {
        do {
            return try JSONDecoder().decode(GoldMembershipState.self, from: Data(contentsOf: stateURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            throw DiscordGoldError.storageFailed
        }
    }

    private func saveState(_ state: GoldMembershipState) throws {
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
        } catch {
            throw DiscordGoldError.storageFailed
        }
    }

    private func loadRefreshToken() throws -> String? {
        do {
            guard let data = try secrets.read(Self.refreshKey),
                  let token = String(data: data, encoding: .utf8), !token.isEmpty else { return nil }
            return token
        } catch {
            throw DiscordGoldError.storageFailed
        }
    }

    private func saveRefreshToken(_ token: String) throws {
        do {
            try secrets.write(Data(token.utf8), for: Self.refreshKey)
        } catch {
            throw DiscordGoldError.storageFailed
        }
    }

    private func recordSignIn(refreshToken: String) throws {
        let previousToken = try loadRefreshToken()
        try saveRefreshToken(refreshToken)
        do {
            try saveState(GoldMembershipState(checkedAt: clock()))
            lockedInMemory = false
        } catch {
            do {
                if let previousToken {
                    try saveRefreshToken(previousToken)
                } else {
                    try secrets.remove(Self.refreshKey)
                }
            } catch {
                try? clearState()
            }
            throw DiscordGoldError.storageFailed
        }
    }

    private func clearState() throws {
        lockedInMemory = true
        var failed = false
        do {
            try FileManager.default.removeItem(at: stateURL)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            // Already locked on disk.
        } catch {
            failed = true
        }
        do {
            try secrets.remove(Self.refreshKey)
        } catch {
            failed = true
        }
        if failed { throw DiscordGoldError.storageFailed }
    }

    private static func formEncode(_ value: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: unreserved)!.replacingOccurrences(of: "%20", with: "+")
    }

    private static func randomToken(byteCount: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<byteCount).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private final class DiscordRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
