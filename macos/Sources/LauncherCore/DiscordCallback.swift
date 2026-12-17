import Foundation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public enum DiscordCallbackError: Error, Equatable {
    case portBusy, timedOut, denied, browserUnavailable, unavailable
}

public struct DiscordCallback: Sendable {
    private let port: UInt16
    private let timeout: Duration

    public init() {
        self.init(port: 47813, timeout: .seconds(180))
    }

    init(port: UInt16, timeout: Duration) {
        self.port = port
        self.timeout = timeout
    }

    #if canImport(AppKit)
    public func authorize(_ url: URL, state: String) async throws -> String {
        guard url.scheme == "https", url.host == "discord.com", url.path == "/oauth2/authorize"
        else { throw DiscordCallbackError.browserUnavailable }
        return try await listen(state: state) { _ in
            await MainActor.run { NSWorkspace.shared.open(url) }
        }
    }
    #endif

    func listen(state: String, openBrowser: @Sendable (UInt16) async -> Bool) async throws -> String {
        #if canImport(Darwin)
        let stream = SOCK_STREAM
        #else
        let stream = Int32(SOCK_STREAM.rawValue)
        #endif
        let server = socket(AF_INET, stream, 0)
        guard server >= 0 else { throw DiscordCallbackError.unavailable }
        defer { close(server) }
        // Allow an immediate new sign-in while an old connection is in TIME_WAIT.
        var reuse: Int32 = 1
        guard setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size)) == 0
        else { throw DiscordCallbackError.unavailable }
        var address = sockaddr_in()
        #if canImport(Darwin)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        address.sin_port = port.bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        try withUnsafeMutablePointer(to: &address) { pointer in
            try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                guard bind(server, socketAddress, length) == 0 else {
                    throw errno == EADDRINUSE ? DiscordCallbackError.portBusy : .unavailable
                }
                guard getsockname(server, socketAddress, &length) == 0 else {
                    throw DiscordCallbackError.unavailable
                }
            }
        }
        #if canImport(Darwin)
        let listening = Darwin.listen(server, 4)
        #else
        let listening = Glibc.listen(server, 4)
        #endif
        guard listening == 0, fcntl(server, F_SETFL, O_NONBLOCK) == 0 else {
            throw DiscordCallbackError.unavailable
        }
        let boundPort = UInt16(bigEndian: address.sin_port)
        try Task.checkCancellation()
        guard await openBrowser(boundPort) else { throw DiscordCallbackError.browserUnavailable }
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            try Task.checkCancellation()
            let client = accept(server, nil, nil)
            guard client >= 0 else {
                guard errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR else {
                    throw DiscordCallbackError.unavailable
                }
                try await Task.sleep(for: .milliseconds(25))
                continue
            }
            defer { close(client) }
            guard fcntl(client, F_SETFL, O_NONBLOCK) == 0 else { continue }
            let readUntil = min(deadline, clock.now + .seconds(2))
            var request = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while clock.now < readUntil, request.count < 8192 {
                let count = recv(client, &buffer, buffer.count, 0)
                if count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) {
                    try await Task.sleep(for: .milliseconds(10))
                    continue
                }
                guard count > 0 else { break }
                request.append(contentsOf: buffer.prefix(count))
                if request.range(of: Data("\r\n\r\n".utf8)) != nil { break }
            }
            try Task.checkCancellation()
            guard clock.now < deadline else { throw DiscordCallbackError.timedOut }
            guard let result = Self.parse(request, port: boundPort, state: state) else {
                reply(client, "Nothing here", "This address only finishes a DeathlyLauncher sign-in.", valid: false)
                continue
            }
            switch result {
            case .success(let code):
                reply(client, "Signed in", "Go back to DeathlyLauncher. You can close this tab.")
                return code
            case .failure(let error):
                reply(client, "Sign-in cancelled", "Nothing was shared with DeathlyLauncher. You can close this tab.")
                throw error
            }
        }
        throw DiscordCallbackError.timedOut
    }

    static func parse(_ data: Data, port: UInt16, state: String) -> Result<String, DiscordCallbackError>? {
        guard data.count <= 8192, !state.isEmpty, let raw = String(data: data, encoding: .utf8),
              let end = raw.range(of: "\r\n\r\n") else { return nil }
        let lines = raw[..<end.lowerBound].components(separatedBy: "\r\n")
        let fields = lines[0].split(separator: " ")
        let hosts = lines.dropFirst().filter { $0.lowercased().hasPrefix("host:") }
        guard hosts.count == 1, hosts[0].dropFirst(5).trimmingCharacters(in: .whitespaces).lowercased() == "localhost:\(port)",
              fields.count == 3, fields[0] == "GET", fields[1].hasPrefix("/deathly-gold?"),
              let url = URLComponents(string: String(fields[1])), url.fragment == nil,
              let items = url.queryItems else { return nil }
        let states = items.filter { $0.name == "state" }
        let codes = items.filter { $0.name == "code" }
        guard states.count == 1, states[0].value == state, codes.count <= 1 else { return nil }
        guard !items.contains(where: { $0.name == "error" }),
              let code = codes.first?.value, !code.isEmpty else { return .failure(.denied) }
        return .success(code)
    }

    private func reply(_ client: Int32, _ heading: String, _ message: String, valid: Bool = true) {
        let body = """
        <!doctype html><meta charset="utf-8"><title>DeathlyLauncher</title>
        <style>body{background:#1B1D1A;color:#ECEBDF;font:16px system-ui;text-align:center;padding-top:18vh}h1{color:#C9A04F}</style>
        <h1>\(heading)</h1><p>\(message)</p>
        """
        let status = valid ? "200 OK" : "404 Not Found"
        let headers = ["HTTP/1.1 \(status)", "Cache-Control: no-store", "Referrer-Policy: no-referrer",
                       "Connection: close", "Content-Type: text/html; charset=utf-8", "Content-Length: \(body.utf8.count)"]
        let response = Data((headers.joined(separator: "\r\n") + "\r\n\r\n" + body).utf8)
        #if canImport(Darwin)
        var flag: Int32 = 1
        guard setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &flag, socklen_t(MemoryLayout<Int32>.size)) == 0 else { return }
        let flags: Int32 = 0
        #else
        let flags = Int32(MSG_NOSIGNAL)
        #endif
        _ = response.withUnsafeBytes { send(client, $0.baseAddress, $0.count, flags) }
    }
}
