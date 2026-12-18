import Foundation

enum WizardLoginPacket {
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

// Wine may announce a stable form before AppKit registers its foreground app.
// Wait only during startup. Never reacquire focus after losing it.
struct WizardStartup {
    enum Step { case wait, handoff, ready, stop }
    private var requested = false
    private var finished = false

    mutating func advance(active: Bool, launcherFront: Bool, helperWaiting: Bool) -> Step {
        guard !finished, helperWaiting else { finished = true; return .stop }
        if active { finished = true; return .ready }
        guard launcherFront else { finished = true; return .stop }
        if requested { return .wait }
        requested = true
        return .handoff
    }
}

#if os(macOS)
import AppKit
import CryptoKit

@MainActor
public enum WizardLogin {
    public enum Outcome {
        case manual, existing, unverified, stopped, focus, keychain, logUnavailable, refused, unknown, accepted, running(GameSession)
    }

    private static let patcherName = "WizardLauncher.exe"
    private static var patchers: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { !$0.isTerminated && $0.localizedName == patcherName }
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
    private static func start(_ plan: GameLaunch, executable: String, input: FileHandle,
                              output: FileHandle = .nullDevice) throws -> Process {
        let root = plan.bin.deletingLastPathComponent()
        let process = Process()
        process.executableURL = plan.runner
        process.currentDirectoryURL = root
        process.arguments = Array(plan.arguments.prefix(6)) + [String(plan.arguments[6].dropLast(4)), "--cx-app", executable]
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

    public static func attempt(_ plan: GameLaunch, account: Account, store: AccountStore,
                               enabled: () -> Bool, report: (String) -> Void) async -> Outcome {
        guard plan.game == .wizardUS, account.game == .wizardUS, !account.autoLoginRefused,
              enabled(), let helper = helperURL,
              await Task.detached(operation: { plan.verifiedPublisher() }).value else { return .manual }
        guard patchers.isEmpty, !NSWorkspace.shared.runningApplications.contains(where: {
            $0.localizedName == "Wizard101.exe" || $0.localizedName == plan.client
        }) else { return .existing }
        let root = plan.bin.deletingLastPathComponent()
        let binary = root.appendingPathComponent("Wizard101.exe")
        guard binary.resolvingSymlinksInPath().path == binary.path,
              (try? binary.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              plan.runner.resolvingSymlinksInPath().path.hasPrefix(plan.app.path + "/Contents/SharedSupport/"),
              !helper.path.contains("\\"), !helper.path.contains(":") else { return .manual }
        let since = UInt64(Date().timeIntervalSince1970 * 1_000_000)
        // The helper starts the bootstrapper inside a new, unnamed Windows job.
        // Its READY response requires a focused patcher descended from that job.
        let input = Pipe(), output = Pipe()
        let writer = input.fileHandleForWriting, reader = output.fileHandleForReading
        defer { try? writer.close(); try? reader.close() }
        let path = "Z:" + helper.path.replacingOccurrences(of: "/", with: "\\")
        guard enabled(), !Task.isCancelled, let marker = LaunchMarker(endpoint: output.fileHandleForWriting),
              fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0,
              let wrapper = try? start(plan, executable: path, input: input.fileHandleForReading,
                                       output: marker.endpoint) else { return .manual }
        try? input.fileHandleForReading.close()
        report("Keep the official Wizard101 login form in front and leave the fields untouched.")
        guard let ready = await line(reader, seconds: 75, valid: {
            enabled() && patchers.count <= 1 && wrapper.isRunning
        }), ready == "DLREADYA" || ready == "DLREADYB" else { return .stopped }
        guard patchers.count == 1, let app = patchers.first,
              let identity = GameSession.inspect(app, plan, expected: patcherName) else { return .unverified }
        func waiting() -> Bool {
            var fd = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
            return wrapper.isRunning && poll(&fd, 1, 0) == 0
        }
        func registered() -> Bool {
            guard patchers.count == 1, enabled(), !Task.isCancelled, waiting(),
                  let current = GameSession.inspect(app, plan, expected: patcherName) else { return false }
            return current.matches(plan, since: since, expected: patcherName) &&
                current.isSameRegistration(as: identity)
        }
        let workspace = NSWorkspace.shared
        func foreground() -> Bool {
            app.isActive && workspace.frontmostApplication?.processIdentifier == identity.pid
        }
        var startup = WizardStartup()
        let deadline = ContinuousClock.now + .seconds(4)
        startupLoop: while ContinuousClock.now < deadline {
            guard registered() else { return .unverified }
            let launcherFront = NSApp.isActive && workspace.frontmostApplication?.processIdentifier == getpid()
            switch startup.advance(active: foreground(), launcherFront: launcherFront, helperWaiting: waiting()) {
            case .stop: return .focus
            case .ready: break startupLoop
            case .handoff:
                // One cooperative opening request from the still-active launcher.
                // No forced focus, retries, or requests after credential access.
                if #available(macOS 14, *) { NSApp.yieldActivation(to: app) }
                _ = app.activate(options: [])
            case .wait: break
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        func owned() -> Bool { registered() && foreground() }
        guard owned() else { return .focus }
        guard helperURL == helper else { return .unverified }
        let bank = ready == "DLREADYA" ? "BankA" : "BankB"
        let log = root.appendingPathComponent("PatchClient/\(bank)/WizardLauncher.Log.txt")
        guard log.path == log.resolvingSymlinksInPath().path else { return .logUnavailable }
        guard let password = try? await Task.detached(operation: { try store.revealPassword(for: account.id) }).value,
              var packet = WizardLoginPacket.make(username: account.username, password: password) else { return .keychain }
        defer { packet.resetBytes(in: 0..<packet.count) }
        guard owned() else { return .focus }
        guard let reply = WizardLoginReply(log: log) else { return .logUnavailable }
        do {
            try store.reserveWizardLogin(account)
            guard owned() else { return .unknown }
            try writer.write(contentsOf: packet)
            packet.resetBytes(in: 0..<packet.count)
            try writer.close()
        } catch { return .unknown }
        guard await line(reader, seconds: 15, valid: { !Task.isCancelled }) == "DLSENT" else { return .unknown }
        report("Submitted once. Complete any verification or Play prompt in the official launcher.")
        let revision = GameRevision(bin: plan.bin, game: plan.game)
        var accepted = false
        for _ in 0..<240 {
            if Task.isCancelled { return .unknown }
            let response = reply.result()
            switch response {
            case .refused: return .refused
            case .accepted: accepted = true
            case nil: break
            }
            let clients = NSWorkspace.shared.runningApplications.compactMap { app -> (NSRunningApplication,ClientIdentity)? in
                guard let id = GameSession.inspect(app, plan), id.matches(plan, since: since),
                      marker.owns(id.pid) else { return nil }
                return (app,id)
            }
            if clients.count == 1, let (client, id) = clients.first {
                if response == .accepted { try? store.confirmWizardLogin(account) }
                return .running(GameSession(client, id, wrapper, plan, revision, marker))
            }
            if !accepted && app.isTerminated { return .unknown }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return accepted ? .accepted : .unknown
    }
}
#endif
