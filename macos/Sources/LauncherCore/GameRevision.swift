import Foundation

/// Captures log boundaries immediately before starting one client.
public struct GameRevision: Sendable {
    private let snapshot: ClientLogSnapshot?
    private let game: GameVersion
    private let installed: String?
    private static let revisionPattern = #"^r[0-9]+\.[A-Za-z0-9_]+$"#
    private static let logPattern = #"UrlPrefix=\S*/V_(r[0-9]+\.[A-Za-z0-9_]+)/"#
    private static let patchedPattern = #"\bCLIENT\s+Patched\b"#

    public init(bin: URL, game: GameVersion) {
        self.game = game
        snapshot = ClientLogSnapshot(bin: bin, game: game)
        installed = Self.readRevision(bin.appendingPathComponent("revision.dat"))
    }

    /// The title can precede the login screen. Pirate reports patch completion
    /// early, before initializing the graphical client and loading its UI data.
    public func loginReady() -> Bool {
        guard let streams = snapshot?.freshLines(limit: 256 * 1024, allowReset: true),
              streams.count == 1, let lines = streams.first,
              !lines.contains(where: { $0.contains("LOGIN RESPONSE:") }) else { return false }
        switch game {
        case .wizardUS:
            return lines.contains { $0.range(of: Self.patchedPattern, options: .regularExpression) != nil }
        case .pirateUS:
            guard let patched = lines.lastIndex(where: {
                $0.contains("CLIENTPATCHER") && $0.contains("All patching completed.")
            }), let graphics = lines[patched...].firstIndex(where: {
                $0.contains("Pirate.cpp") && $0.contains("About to initialize graphical client.")
            }) else { return false }
            return lines[graphics...].contains {
                $0.contains("PATCHLIST") && $0.contains("CharacterCreation: completed patching.")
            }
        case .wizardEU:
            return false
        }
    }

    public func needsUpdate() -> Bool? {
        guard let streams = snapshot?.freshLines(limit: 256 * 1024, allowReset: true),
              let regex = try? NSRegularExpression(pattern: Self.logPattern) else { return nil }
        var revision: String?
        var outdated = false
        for text in streams.flatMap({ $0 }) {
            if text.range(of: "client is out of date", options: .caseInsensitive) != nil { outdated = true }
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                let found = String(text[range])
                if let revision, revision != found { return nil }
                revision = found
            }
        }
        if outdated { return true }
        guard let installed else { return nil }
        return revision.map { $0 != installed }
    }

    private static func readRevision(_ url: URL) -> String? {
        guard let (file, _) = ClientLogSnapshot.openRegularFile(url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 513), data.count <= 512,
              let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              value.range(of: revisionPattern, options: .regularExpression) != nil
        else { return nil }
        return value
    }
}

/// A snapshot of a log family, identified by filesystem identity so renames do
/// not turn existing bytes into fresh replies. Each stream is kept separate.
struct ClientLogSnapshot: Sendable {
    struct Identity: Hashable, Sendable {
        let device: dev_t
        let inode: ino_t
        let birthSeconds: Int
        let birthNanoseconds: Int
    }

    private struct Boundary: Sendable {
        let offset: UInt64
        let marker: Data
    }

    private let directory: URL
    private let prefix: String?
    private let singleLog: URL?
    private let boundaries: [Identity: Boundary]

    var hasFiles: Bool { !boundaries.isEmpty }

    init?(bin: URL, game: GameVersion) {
        let directory = game == .pirateUS ? bin.appendingPathComponent("Logs", isDirectory: true) : bin
        self.init(directory: directory, prefix: game == .pirateUS ? "Captains" : "WizardClient", singleLog: nil)
    }

    init?(log: URL) {
        self.init(directory: log.deletingLastPathComponent(), prefix: nil, singleLog: log)
    }

    private init?(directory: URL, prefix: String?, singleLog: URL?) {
        guard directory.resolvingSymlinksInPath().path == directory.standardizedFileURL.path else { return nil }
        self.directory = directory
        self.prefix = prefix
        self.singleLog = singleLog
        guard let urls = Self.logs(in: directory, prefix: prefix, singleLog: singleLog) else { return nil }
        var boundaries: [Identity: Boundary] = [:]
        for url in urls {
            guard let (file, identity) = Self.openRegularFile(url) else { return nil }
            defer { try? file.close() }
            guard let end = try? file.seekToEnd(), let marker = Self.marker(file, end: end) else { return nil }
            boundaries[identity] = Boundary(offset: end, marker: marker)
        }
        self.boundaries = boundaries
    }

    func freshLines(limit: UInt64, allowReset: Bool) -> [[String]]? {
        guard let urls = Self.logs(in: directory, prefix: prefix, singleLog: singleLog) else { return nil }
        var streams: [[String]] = []
        var seen = Set<Identity>()
        for url in urls {
            guard let (file, identity) = Self.openRegularFile(url) else { return nil }
            defer { try? file.close() }
            guard seen.insert(identity).inserted else { continue }
            guard let end = try? file.seekToEnd() else { return nil }
            var offset: UInt64 = 0
            var expectedMarker = Data()
            var startsOnLine = true
            if let previous = boundaries[identity], end >= previous.offset,
               Self.marker(file, end: previous.offset) == previous.marker {
                offset = previous.offset
                expectedMarker = previous.marker
                startsOnLine = previous.marker.last.map { $0 == 0x0a } ?? true
            } else if allowReset {
                // Some rotations copy the original rather than renaming it.
                // Preserve a recognizable old boundary in the copied stream.
                let copiedBoundaries = boundaries.values.filter { previous in
                    previous.offset > 0 && end >= previous.offset &&
                        Self.marker(file, end: previous.offset) == previous.marker
                }
                if let copied = copiedBoundaries.max(by: { $0.offset < $1.offset }) {
                    offset = copied.offset
                    expectedMarker = copied.marker
                    startsOnLine = copied.marker.last == 0x0a
                }
            } else {
                // After submission, a replacement or reset may contain copied
                // history or may have lost a conflicting response.
                return nil
            }
            guard end > offset else { continue }
            let start = max(offset, end - min(end, limit))
            if start > offset {
                guard allowReset else { return nil }
                startsOnLine = false
            }
            guard let data = Self.read(file, start: start, count: end - start),
                  let (confirmedFile, confirmedIdentity) = Self.openRegularFile(url) else { return nil }
            defer { try? confirmedFile.close() }
            guard confirmedIdentity == identity,
                  let confirmedEnd = try? confirmedFile.seekToEnd(), confirmedEnd >= end,
                  Self.read(confirmedFile, start: start, count: end - start) == data else { return nil }
            if Self.marker(confirmedFile, end: offset) != expectedMarker {
                return nil
            }
            var lines = data.split(separator: 0x0a, omittingEmptySubsequences: false)
            lines.removeLast()
            if !startsOnLine, !lines.isEmpty { lines.removeFirst() }
            streams.append(lines.map { String(decoding: $0, as: UTF8.self) })
        }
        if !allowReset, !Set(boundaries.keys).isSubset(of: seen) { return nil }
        return streams
    }

    private static func logs(in directory: URL, prefix: String?, singleLog: URL?) -> [URL]? {
        if let singleLog { return [singleLog] }
        guard let prefix else { return nil }
        do {
            let files = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            )
            return files.filter { $0.pathExtension == "log" && $0.lastPathComponent.hasPrefix(prefix) }
        } catch {
            // Pirate may create Logs on first launch.
            if !FileManager.default.fileExists(atPath: directory.path) { return [] }
            return nil
        }
    }

    static func openRegularFile(_ url: URL) -> (FileHandle, Identity)? {
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return -1 as Int32 }
            return open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        }
        guard descriptor >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            try? file.close()
            return nil
        }
        #if os(macOS)
        return (file, Identity(device: info.st_dev, inode: info.st_ino,
                               birthSeconds: info.st_birthtimespec.tv_sec,
                               birthNanoseconds: info.st_birthtimespec.tv_nsec))
        #else
        return (file, Identity(device: info.st_dev, inode: info.st_ino, birthSeconds: 0, birthNanoseconds: 0))
        #endif
    }

    private static func marker(_ file: FileHandle, end: UInt64) -> Data? {
        let count = min(end, 64)
        return count == 0 ? Data() : read(file, start: end - count, count: count)
    }

    private static func read(_ file: FileHandle, start: UInt64, count: UInt64) -> Data? {
        do {
            try file.seek(toOffset: start)
            guard let data = try file.read(upToCount: Int(count)), data.count == Int(count) else { return nil }
            return data
        } catch {
            return nil
        }
    }
}
