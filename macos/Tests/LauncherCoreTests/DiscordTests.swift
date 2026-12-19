import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LauncherCore

final class DiscordTests: XCTestCase {
    private let checkedAt = Date(timeIntervalSince1970: 1_775_000_000)
    private let tokens = Data(#"{"access_token":"first-access","refresh_token":"first-refresh"}"#.utf8)
    private let rotated = Data(#"{"access_token":"rotated-access","refresh_token":"rotated-refresh"}"#.utf8)
    private var directory: URL!
    private var secrets: MemorySecrets!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        secrets = MemorySecrets()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    func testAuthorizationAndTokenUsePublicPKCEFlow() async throws {
        let http = MockHTTP([.response(200, tokens), .response(200, Data())])
        let verifierBox = VerifierBox()
        let service = makeService(http: http, callback: { url, state in
            let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            let values = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value) })
            XCTAssertEqual(url.scheme, "https")
            XCTAssertEqual(url.host, "discord.com")
            XCTAssertEqual(url.path, "/oauth2/authorize")
            XCTAssertEqual(values["response_type"], "code")
            XCTAssertEqual(values["client_id"], "1570876492827594873")
            XCTAssertEqual(values["scope"], "guilds.members.read")
            XCTAssertEqual(values["redirect_uri"], "http://localhost:47813/deathly-gold")
            XCTAssertEqual(values["code_challenge_method"], "S256")
            XCTAssertEqual(values["code_challenge"], "test-challenge")
            XCTAssertEqual(values["state"], state)
            XCTAssertEqual(state.count, 43)
            XCTAssertTrue(state.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
            return "a +&=é"
        }, challenge: { verifier in
            verifierBox.set(verifier)
            return "test-challenge"
        })
        let outcome = try await service.signIn()
        XCTAssertEqual(outcome, .member)
        let requests = await http.requests
        XCTAssertEqual(requests.count, 2)
        let token = requests[0]
        XCTAssertEqual(token.url?.absoluteString, "https://discord.com/api/oauth2/token")
        XCTAssertEqual(token.httpMethod, "POST")
        XCTAssertEqual(token.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        let body = try XCTUnwrap(token.httpBody.flatMap { String(data: $0, encoding: .utf8) })
        let verifier = try XCTUnwrap(verifierBox.read())
        XCTAssertEqual(verifier.count, 64)
        XCTAssertTrue(verifier.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        XCTAssertEqual(body, "client_id=1570876492827594873&grant_type=authorization_code&code=a+%2B%26%3D%C3%A9&redirect_uri=http%3A%2F%2Flocalhost%3A47813%2Fdeathly-gold&code_verifier=\(verifier)")
        let member = requests[1]
        XCTAssertEqual(member.url?.absoluteString, "https://discord.com/api/v10/users/@me/guilds/1308128592432988222/member")
        XCTAssertEqual(member.httpMethod, "GET")
        XCTAssertEqual(member.value(forHTTPHeaderField: "Authorization"), "Bearer first-access")
        let persisted = try Data(contentsOf: directory.appendingPathComponent("gold.json"))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: persisted) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["checkedAt"])
        XCTAssertEqual(secrets.tokens(), ["first-refresh"])
        let state = try await service.state()
        XCTAssertEqual(state?.checkedAt, checkedAt)
    }

    func testCancelledMembershipDoesNotPersist() async throws {
        let http = MockHTTP([.response(200, tokens), .response(200, Data())]) { request in
            if request.httpMethod == "GET" { withUnsafeCurrentTask { $0?.cancel() } }
        }
        let service = makeService(http: http)
        do {
            _ = try await Task { try await service.signIn() }.value
            XCTFail("Cancelled sign-in succeeded")
        } catch is CancellationError {}
        XCTAssertTrue(secrets.tokens().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("gold.json").path))
    }

    func testSignInLocksForNonmemberAndUnknown() async throws {
        for (status, expected): (Int, DiscordMembership) in [(404, .notMember), (401, .unknown), (302, .unknown)] {
            let service = makeService(http: MockHTTP([.response(200, tokens), .response(status, Data())]))
            let outcome = try await service.signIn()
            XCTAssertEqual(outcome, expected)
            let state = try await service.state()
            XCTAssertNil(state)
            XCTAssertTrue(secrets.tokens().isEmpty)
        }
    }

    func testCallbackFailureStopsExchangeAndRejectionDoesNotIncludeResponseBody() async throws {
        let empty = MockHTTP([])
        let denied = makeService(http: empty, callback: { _, _ in throw DiscordCallbackError.denied })
        do {
            _ = try await denied.signIn()
            XCTFail("Expected denial")
        } catch let error as DiscordCallbackError {
            XCTAssertEqual(error, .denied)
        }
        let requests = await empty.requests
        XCTAssertTrue(requests.isEmpty)
        let rejected = makeService(http: MockHTTP([.response(401, Data("sensitive error detail".utf8))]))
        do {
            _ = try await rejected.signIn()
            XCTFail("Expected token exchange rejection")
        } catch let error as DiscordGoldError {
            XCTAssertEqual(error, .tokenRejected(status: 401))
        }
    }

    func testRecheckPreservesOriginalDateAndPersistsRotatedCredentialBeforeMembership() async throws {
        try await establishMembership()
        let due = checkedAt.addingTimeInterval(DiscordGoldService.recheckInterval)
        let beforeDueHTTP = MockHTTP([])
        let beforeDue = makeService(http: beforeDueHTTP, now: due.addingTimeInterval(-1))
        let skipped = try await beforeDue.recheck()
        XCTAssertEqual(skipped, .skipped)
        let beforeDueRequests = await beforeDueHTTP.requests
        XCTAssertTrue(beforeDueRequests.isEmpty)

        let goldSecrets = try XCTUnwrap(secrets)
        let rotationHTTP = MockHTTP([.response(200, rotated), .offline], inspect: { request in
            if request.url?.path.hasSuffix("/member") == true {
                XCTAssertEqual(goldSecrets.tokens(), ["rotated-refresh"])
            }
        })
        let rotationService = makeService(http: rotationHTTP, now: due)
        let unknown = try await rotationService.recheck()
        XCTAssertEqual(unknown, .unknown)
        let offlineState = try await rotationService.state()
        XCTAssertEqual(offlineState?.checkedAt, checkedAt)

        let renewalHTTP = MockHTTP([.response(200, tokens), .response(200, Data())])
        let renewal = makeService(http: renewalHTTP, now: due)
        let success = try await renewal.recheck()
        XCTAssertEqual(success, .member)
        let renewalRequests = await renewalHTTP.requests
        let body = try XCTUnwrap(renewalRequests.first?.httpBody.flatMap { String(data: $0, encoding: .utf8) })
        XCTAssertEqual(body, "client_id=1570876492827594873&grant_type=refresh_token&refresh_token=rotated-refresh")
        let renewed = try await renewal.state()
        XCTAssertEqual(renewed?.checkedAt, due)
    }

    func testDueRecheckLocksOnlyForDefiniteLossAndDisconnectClearsCredential() async throws {
        let definitelyLost: [(responses: [MockHTTP.Response], result: GoldRecheckResult)] = [
            ([.response(400, Data())], .revoked),
            ([.response(401, Data())], .revoked),
            ([.response(200, rotated), .response(404, Data())], .notMember)
        ]
        let due = checkedAt.addingTimeInterval(DiscordGoldService.recheckInterval)
        for (responses, result) in definitelyLost {
            try await establishMembership()
            let offline = makeService(http: MockHTTP([.offline]), now: due)
            let unknown = try await offline.recheck()
            XCTAssertEqual(unknown, .unknown)
            let unlocked = try await offline.state()
            XCTAssertEqual(unlocked?.checkedAt, checkedAt)

            let removed = makeService(http: MockHTTP(responses), now: due)
            let outcome = try await removed.recheck()
            XCTAssertEqual(outcome, result)
            let state = try await removed.state()
            XCTAssertNil(state)
            XCTAssertTrue(secrets.tokens().isEmpty)
        }
        try await establishMembership()
        let disconnected = makeService(http: MockHTTP([]))
        try await disconnected.disconnect()
        try await disconnected.disconnect()
        let state = try await disconnected.state()
        XCTAssertNil(state)
        XCTAssertTrue(secrets.tokens().isEmpty)
    }

    func testSignInRollsBackCredentialWhenStateCannotBeSaved() async throws {
        try Data().write(to: directory)
        let firstSignIn = makeService(http: MockHTTP([.response(200, tokens), .response(200, Data())]))
        await assertStorageFailure { _ = try await firstSignIn.signIn() }
        XCTAssertTrue(secrets.tokens().isEmpty)

        try FileManager.default.removeItem(at: directory)
        try await establishMembership()
        let stateURL = directory.appendingPathComponent("gold.json")
        try FileManager.default.removeItem(at: stateURL)
        try FileManager.default.createDirectory(at: stateURL, withIntermediateDirectories: false)
        let replacement = makeService(http: MockHTTP([.response(200, rotated), .response(200, Data())]))
        await assertStorageFailure { _ = try await replacement.signIn() }
        XCTAssertEqual(secrets.tokens(), ["first-refresh"])
    }

    func testRevocationClearsCredentialWhenMetadataCannotBeRemoved() async throws {
        try await establishMembership()
        let location = try XCTUnwrap(directory)
        let http = MockHTTP([.response(401, Data())], inspect: { _ in
            do {
                try FileManager.default.removeItem(at: location)
                try Data().write(to: location)
            } catch {
                XCTFail("Could not obstruct metadata removal: \(error)")
            }
        })
        let due = checkedAt.addingTimeInterval(DiscordGoldService.recheckInterval)
        let service = makeService(http: http, now: due)
        await assertStorageFailure { _ = try await service.recheck() }
        XCTAssertTrue(secrets.tokens().isEmpty)
        let state = try await service.state()
        XCTAssertNil(state)
    }

    #if canImport(CryptoKit)
    func testPKCEChallengeMatchesRFC7636() throws {
        XCTAssertEqual(
            try DiscordGoldService.pkceChallenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        )
    }
    #endif

    private func establishMembership() async throws {
        let service = makeService(http: MockHTTP([.response(200, tokens), .response(200, Data())]))
        let outcome = try await service.signIn()
        XCTAssertEqual(outcome, .member)
    }

    private func assertStorageFailure(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            XCTFail("Expected storage failure")
        } catch {
            XCTAssertEqual(error as? DiscordGoldError, .storageFailed)
        }
    }

    private func makeService(
        http: MockHTTP,
        now: Date? = nil,
        callback: @escaping DiscordGoldService.Callback = { _, _ in "authorization-code" },
        challenge: @escaping DiscordGoldService.Challenge = { _ in "test-challenge" }
    ) -> DiscordGoldService {
        let timestamp = now ?? checkedAt
        return DiscordGoldService(directory: directory, secrets: secrets, callback: callback,
                                  clock: { timestamp }, challenge: challenge, transport: { try await http.send($0) })
    }
}

private actor MockHTTP {
    enum Response {
        case response(Int, Data)
        case offline
    }

    private var responses: [Response]
    private let inspect: @Sendable (URLRequest) -> Void
    private(set) var requests: [URLRequest] = []

    init(_ responses: [Response], inspect: @escaping @Sendable (URLRequest) -> Void = { _ in }) {
        self.responses = responses
        self.inspect = inspect
    }

    func send(_ request: URLRequest) throws -> (Data, Int) {
        requests.append(request)
        inspect(request)
        guard !responses.isEmpty else {
            XCTFail("Unexpected HTTP request")
            throw URLError(.badServerResponse)
        }
        switch responses.removeFirst() {
        case let .response(status, data): return (data, status)
        case .offline: throw URLError(.notConnectedToInternet)
        }
    }
}

private final class MemorySecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    func read(_ key: String) throws -> Data? { lock.withLock { values[key] } }
    func write(_ value: Data, for key: String) throws { lock.withLock { values[key] = value } }
    func remove(_ key: String) throws { lock.withLock { values[key] = nil } }
    func tokens() -> [String] { lock.withLock { values.values.compactMap { String(data: $0, encoding: .utf8) } } }
}

private final class VerifierBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    func set(_ verifier: String) { lock.withLock { value = verifier } }
    func read() -> String? { lock.withLock { value } }
}
