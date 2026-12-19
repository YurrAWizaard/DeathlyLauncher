import Foundation

enum GameLoginPacket {
    static func make(username: String, password: String) -> Data? {
        var data = Data()
        for field in [username, password] {
            guard (1...512).contains(field.utf8.count),
                  !field.utf8.contains(where: { $0 < 32 || $0 == 127 }) else { return nil }
            var length = UInt32(field.utf8.count).littleEndian
            withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: username.utf8)
        data.append(contentsOf: password.utf8)
        return data
    }
}

#if os(macOS)
import AppKit
import CryptoKit

@MainActor
public enum GameLogin {
    public enum Outcome {
        case manual, reservationFailed, unverified, stopped, keychain, logUnavailable, refused, outdated, unknown, accepted
    }

    public static var available: Bool { helperURL != nil }

    private static var helperURL: URL? {
        guard let hash = Bundle.main.object(forInfoDictionaryKey: "DLWizardLoginSHA256") as? String,
              let url = Bundle.main.url(forResource: "WizardLogin", withExtension: "exe"),
              url.resolvingSymlinksInPath().path == url.path,
              let bytes = try? Data(contentsOf: url),
              SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == hash else { return nil }
        return url
    }

    // The helper never receives a credential in its command line or environment.
    // It runs in the client's bottle so it shares the client's wineserver.
    private static func start(_ plan: GameLaunch, executable: String, input: FileHandle,
                              output: FileHandle) throws -> Process {
        let root = plan.bin.deletingLastPathComponent()
        let process = Process()
        process.executableURL = plan.runner
        process.currentDirectoryURL = root
        process.arguments = plan.helperArguments(executable: executable)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        return process
    }

    private static func line(_ file: FileHandle, seconds: Int, valid: () -> Bool) async -> String? {
        let deadline = ContinuousClock.now + .seconds(seconds)
        var bytes = [UInt8]()
        while ContinuousClock.now < deadline && valid() && !Task.isCancelled {
            var fd = pollfd(fd: file.fileDescriptor, events: Int16(POLLIN), revents: 0)
            switch poll(&fd, 1, 0) {
            case 0: try? await Task.sleep(for: .milliseconds(80))
            case 1:
                var byte: UInt8 = 0
                guard read(file.fileDescriptor, &byte, 1) == 1 else { return nil }
                if byte == 10 { return String(bytes: bytes, encoding: .ascii) }
                guard bytes.count < 12 else { return nil }
                bytes.append(byte)
            default: return nil
            }
        }
        return nil
    }

    /// Called only for a saved account from the user's launch queue.
    public static func fill(_ session: GameSession, account: Account, store: AccountStore,
                            enabled: () -> Bool, report: (String) -> Void) async -> Outcome {
        let plan = session.plan
        guard plan.game.hasOfficialMacClient, account.game == plan.game, !account.autoLoginRefused,
              enabled(), let helper = helperURL,
              plan.runner.resolvingSymlinksInPath().path.hasPrefix(plan.app.path + "/Contents/SharedSupport/"),
              !helper.path.contains("\\"), !helper.path.contains(":") else { return .manual }
        func valid() -> Bool { !Task.isCancelled && enabled() && session.canAttributeLogin }
        guard valid() else { return .stopped }
        report("Waiting for \(plan.game.game) to load. Leave the login fields untouched.")
        var loaded = false
        for _ in 0..<360 {
            guard valid() else { return .stopped }
            if await session.loginScreenReady() { loaded = true; break }
            if await session.needsUpdate() == true { return .outdated }
            try? await Task.sleep(for: .milliseconds(500))
        }
        guard loaded else { return .stopped }
        try? await Task.sleep(for: .seconds(2))
        if await session.needsUpdate() == true { return .outdated }
        let input = Pipe(), output = Pipe()
        let writer = input.fileHandleForWriting, reader = output.fileHandleForReading
        defer { try? writer.close(); try? reader.close() }
        let path = "Z:" + helper.path.replacingOccurrences(of: "/", with: "\\")
        guard valid(), helperURL == helper, plan.verifiedPublisher(),
              fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0,
              let wrapper = try? start(plan, executable: path, input: input.fileHandleForReading,
                                       output: output.fileHandleForWriting) else { return .manual }
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        guard await line(reader, seconds: 140, valid: { valid() && wrapper.isRunning }) == "DLREADYC" else {
            return .stopped
        }
        guard valid(), helperURL == helper else { return .unverified }
        guard let password = try? await Task.detached(operation: { try store.revealPassword(for: account) }).value,
              var packet = GameLoginPacket.make(username: account.username, password: password) else { return .keychain }
        defer { packet.resetBytes(in: 0..<packet.count) }
        if await session.needsUpdate() == true { return .outdated }
        guard await session.loginScreenReady(), valid(), wrapper.isRunning, helperURL == helper else { return .unverified }
        session.activate()
        guard let reply = WizardLoginReply(bin: plan.bin, game: plan.game) else { return .logUnavailable }
        let reservation: UUID
        do {
            reservation = try await Task.detached { try store.reserveGameLogin(account, password: password) }.value
        } catch { return .reservationFailed }
        do {
            guard valid(), wrapper.isRunning, await session.loginScreenReady(), valid(), wrapper.isRunning else { return .unknown }
            try writer.write(contentsOf: packet)
            packet.resetBytes(in: 0..<packet.count)
            try writer.close()
        } catch { return .unknown }
        guard await line(reader, seconds: 60, valid: valid) == "DLSENT" else { return .unknown }
        report("Signing in to \(plan.game.game)…")
        var refusedAt: ContinuousClock.Instant?
        for _ in 0..<120 {
            guard valid() else { return .unknown }
            let result = await Task.detached { reply.result() }.value
            guard valid() else { return .unknown }
            switch result {
            case .accepted, .outdated:
                do { try store.confirmGameLogin(account, reservation: reservation) }
                catch { report("Could not clear the sign-in pause. Check the account before launching again.") }
                return result == .accepted ? .accepted : .outdated
            case .refused:
                // Allow a later out-of-date marker to explain this refusal.
                if let refusedAt, ContinuousClock.now - refusedAt >= .seconds(2) { return .refused }
                if refusedAt == nil { refusedAt = .now }
            case nil:
                break
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return refusedAt == nil ? .unknown : .refused
    }
}
#endif
