import Foundation

struct ClientIdentity: Equatable {
    let pid: Int32
    let birth: UInt64
    let image: URL
    let executable: URL

    static func sameFile(_ lhs: URL, _ rhs: URL) -> Bool {
        var a = stat(), b = stat()
        return stat(lhs.path, &a) == 0 && stat(rhs.path, &b) == 0 &&
            a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_mode & S_IFMT == S_IFREG
    }

    // macOS can alternate between the Wine hard link and the original
    // preloader path for the same running process. Compare only after both
    // observations have independently matched the expected preloader inode.
    func isSameRegistration(as other: Self) -> Bool {
        pid == other.pid && birth == other.birth && executable == other.executable
    }

    func matches(_ plan: GameLaunch, since: UInt64, expected: String? = nil) -> Bool {
        pid > 0 && birth >= since && executable.lastPathComponent == (expected ?? plan.client) &&
        executable.deletingLastPathComponent().lastPathComponent.hasPrefix("winetemp-") &&
        Self.sameFile(image, plan.runner.deletingLastPathComponent().appendingPathComponent("wine64-preloader"))
    }
}

struct Registration {
    enum Decision { case waiting, ready, exited, ambiguous }
    private var previous: ClientIdentity?

    mutating func observe(_ clients: [ClientIdentity], wrapperStatus: Int32?, observedClientTerminated: Bool = false) -> Decision {
        guard clients.count < 2 else { return .ambiguous }
        guard let current = clients.first else {
            // A clean wrapper exit can precede AppKit registration. A missing
            // poll alone also says nothing about a previously seen client.
            if previous != nil { return observedClientTerminated ? .exited : .waiting }
            return (wrapperStatus ?? 0) != 0 ? .exited : .waiting
        }
        if let previous { return previous.isSameRegistration(as: current) ? .ready : .ambiguous }
        previous = current
        return .waiting
    }
}

#if os(macOS)
import AppKit

/// Retain the exact endpoint throughout the session to prevent reuse.
/// Direct starts use empty stdin. The patcher uses the status pipe, never the credential pipe.
final class LaunchMarker {
    let endpoint: FileHandle
    private let handle: UInt64

    convenience init?() {
        let pipe = Pipe()
        try? pipe.fileHandleForWriting.close()
        self.init(endpoint: pipe.fileHandleForReading)
    }

    init?(endpoint: FileHandle) {
        self.endpoint = endpoint
        guard let id = Self.handle(getpid(), endpoint.fileDescriptor) else { return nil }
        handle = id
    }

    private static func handle(_ pid: Int32, _ descriptor: Int32) -> UInt64? {
        var info = pipe_fdinfo()
        let size = Int32(MemoryLayout<pipe_fdinfo>.size)
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDPIPEINFO, &info, size) == size,
              info.pipeinfo.pipe_handle != 0 else { return nil }
        return info.pipeinfo.pipe_handle
    }

    func owns(_ pid: Int32) -> Bool {
        // Wine may move the inherited descriptor away from fd 0.
        (0..<256).contains { Self.handle(pid, Int32($0)) == handle }
    }
}


@MainActor
public final class GameSession {
    public enum Outcome { case running(GameSession), exited, uncertain, unavailable }
    private let application: NSRunningApplication
    private let identity: ClientIdentity
    private let marker: LaunchMarker
    private let wrapper: Process
    private let revision: GameRevision
    public let plan: GameLaunch

    init(_ app: NSRunningApplication, _ id: ClientIdentity, _ process: Process,
                 _ plan: GameLaunch, _ revision: GameRevision, _ marker: LaunchMarker) {
        self.marker = marker
        application = app
        identity = id
        wrapper = process
        self.plan = plan
        self.revision = revision
    }

    static func inspect(_ app: NSRunningApplication, _ plan: GameLaunch, expected: String? = nil) -> ClientIdentity? {
        guard !app.isTerminated, app.bundleIdentifier == nil, app.localizedName == (expected ?? plan.client),
              let executable = app.executableURL else { return nil }
        let pid = app.processIdentifier
        var path = [CChar](repeating: 0, count: 4096)
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidpath(pid, &path, 4096) > 0,
              proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == getuid() else { return nil }
        return ClientIdentity(pid: pid, birth: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec,
                              image: URL(fileURLWithPath: String(cString: path)), executable: executable)
    }

    public static func launch(_ plan: GameLaunch) async -> Outcome {
        guard await Task.detached(operation: { plan.verifiedPublisher() }).value else { return .uncertain }
        let baseline = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        let revision = GameRevision(bin: plan.bin, game: plan.game)
        let since = UInt64(Date().timeIntervalSince1970 * 1_000_000)
        guard let marker = LaunchMarker(), let process = try? plan.start(input: marker.endpoint) else { return .unavailable }
        // Wine reparents the client. Wait for exactly one stable registration.
        var registration = Registration()
        var observed: NSRunningApplication?
        for _ in 0..<120 {
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return .uncertain }
            let matches = NSWorkspace.shared.runningApplications.compactMap { app -> (NSRunningApplication, ClientIdentity)? in
                guard !baseline.contains(app.processIdentifier), let id = inspect(app, plan),
                      id.matches(plan, since: since), marker.owns(id.pid) else { return nil }
                return (app, id)
            }
            let status = process.isRunning ? nil : process.terminationStatus
            switch registration.observe(matches.map(\.1), wrapperStatus: status,
                                        observedClientTerminated: observed?.isTerminated == true) {
            case .waiting:
                if let app = matches.first?.0 { observed = app }
            case .ambiguous: return .uncertain
            case .exited: return .exited
            case .ready:
                guard let (app, id) = matches.first else { return .uncertain }
                return .running(GameSession(app, id, process, plan, revision, marker))
            }
        }
        return .uncertain
    }

    public var verified: Bool {
        guard let current = Self.inspect(application, plan) else { return false }
        return current.matches(plan, since: identity.birth) && current.isSameRegistration(as: identity) &&
            marker.owns(current.pid)
    }
    public var terminated: Bool { application.isTerminated }
    /// One cooperative request to bring the verified client forward, as a
    /// freshly started game is on Windows. Never forced or repeated.
    public func activate() {
        guard verified else { return }
        if NSApp.isActive, #available(macOS 14, *) { NSApp.yieldActivation(to: application) }
        _ = application.activate(options: [])
    }
    /// The login screen is shown once the client's own patch check finishes.
    public func loginScreenReady() async -> Bool {
        guard verified, soleClient else { return false }
        let ready = await Task.detached { [revision] in revision.loginReady() }.value
        return ready && verified && soleClient
    }
    public func needsUpdate() async -> Bool? {
        // Other clients may be updating the same log, including ones started elsewhere.
        guard verified, soleClient else { return nil }
        let result = await Task.detached { [revision] in revision.needsUpdate() }.value
        return verified && soleClient ? result : nil
    }

    public var canAttributeLogin: Bool { !terminated && verified && soleClient }

    private var soleClient: Bool {
        !NSWorkspace.shared.runningApplications.contains {
            $0.processIdentifier != identity.pid && !$0.isTerminated && $0.localizedName == plan.client
        }
    }

    public func close() async -> Bool {
        guard verified else { return terminated }
        application.terminate()
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            if terminated { return true }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return false }
        }
        if terminated { return true }
        guard verified else { return false }
        application.forceTerminate()
        for _ in 0..<20 {
            if terminated { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return terminated
    }
}
#endif
