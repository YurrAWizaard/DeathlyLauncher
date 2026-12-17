import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LauncherCore

final class DiscordCallbackTests: XCTestCase {
    func testRejectsWrongHostPathStateAndDuplicates() {
        func parse(_ target: String, host: String = "localhost:47813") -> Result<String, DiscordCallbackError>? {
            let request = "GET \(target) HTTP/1.1\r\nHost: \(host)\r\n\r\n"
            return DiscordCallback.parse(Data(request.utf8), port: 47813, state: "expected")
        }
        let valid = "/deathly-gold?state=expected&code=a%2Bb"
        XCTAssertEqual(parse(valid), .success("a+b"))
        XCTAssertNil(parse(valid, host: "example.org"))
        XCTAssertNil(parse("/favicon.ico?state=expected&code=a"))
        XCTAssertNil(parse("/deathly-gold?state=Expected&code=a"))
        XCTAssertNil(parse(valid + "&state=expected"))
        XCTAssertNil(parse(valid + "&code=b"))
        XCTAssertEqual(parse("/deathly-gold?state=expected&error=access_denied"), .failure(.denied))
    }

    func testTimeoutAndBusyPort() async throws {
        let callback = DiscordCallback(port: 0, timeout: .milliseconds(60))
        do {
            _ = try await callback.listen(state: "test") { port in
                do {
                    _ = try await DiscordCallback(port: port, timeout: .milliseconds(10))
                        .listen(state: "test") { _ in XCTFail("Browser opened with busy port"); return false }
                    XCTFail("Port bound twice")
                } catch {
                    XCTAssertEqual(error as? DiscordCallbackError, .portBusy)
                }
                return true
            }
            XCTFail("Expected timeout")
        } catch {
            XCTAssertEqual(error as? DiscordCallbackError, .timedOut)
        }
    }

    func testLoopbackIgnoresWrongStateThenAcceptsCode() async throws {
        let callback = DiscordCallback(port: 0, timeout: .seconds(4))
        let (ports, continuation) = AsyncStream<UInt16>.makeStream()
        async let browser: Void = simulateBrowser(ports)
        let code = try await callback.listen(state: "right") { port in
            continuation.yield(port)
            continuation.finish()
            return true
        }
        try await browser
        XCTAssertEqual(code, "dummy")
    }

    private func simulateBrowser(_ ports: AsyncStream<UInt16>) async throws {
        for await port in ports {
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }
            for state in ["wrong", "right"] {
                let url = URL(string: "http://localhost:\(port)/deathly-gold?state=\(state)&code=dummy")!
                let (body, response) = try await session.data(from: url)
                XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, state == "right" ? 200 : 404)
                XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("dummy"))
            }
        }
    }
}
