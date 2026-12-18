import Foundation

/// Captures log boundaries immediately before starting one client.
public struct GameRevision: Sendable {
    private struct Identity: Hashable, Sendable {
        let device: UInt64
        let inode: UInt64
    }

    private struct Boundary: Sendable {
        let offset: UInt64
        let fingerprint: Int
    }

    private let directory: URL
    private let prefix: String
    private let installed: String?
    private let boundaries: [Identity: Boundary]
    private static let limit: UInt64 = 256 * 1024
    private static let revisionPattern = #"^r[0-9]+\.[A-Za-z0-9_]+$"#
    private static let logPattern = #"UrlPrefix=\S*/V_(r[0-9]+\.[A-Za-z0-9_]+)/"#

    public init(bin: URL, game: GameVersion) {
        directory = game == .pirateUS ? bin.appendingPathComponent("Logs", isDirectory: true) : bin
        prefix = game == .pirateUS ? "Captains" : "WizardClient"
        installed = Self.readRevision(bin.appendingPathComponent("revision.dat"))

        var boundaries: [Identity: Boundary] = [:]
        for url in Self.logs(in: directory, prefix: prefix) {
            guard let (file, identity) = Self.openRegularFile(url) else { continue }
            defer { try? file.close() }
            guard let end = try? file.seekToEnd(), let fingerprint = Self.marker(file, end: end) else { continue }
            boundaries[identity] = Boundary(offset: end, fingerprint: fingerprint)
        }
        self.boundaries = boundaries
    }

    public func needsUpdate() -> Bool? {
        guard let installed,
              let regex = try? NSRegularExpression(pattern: Self.logPattern) else { return nil }
        var revision: String?
        for url in Self.logs(in: directory, prefix: prefix) {
            guard let (file, identity) = Self.openRegularFile(url) else { continue }
            defer { try? file.close() }
            guard let end = try? file.seekToEnd(), end > 0 else { continue }

            // A rename retains its identity. A replaced or truncated file starts a new stream.
            var offset: UInt64 = 0
            if let previous = boundaries[identity], end >= previous.offset,
               Self.marker(file, end: previous.offset) == previous.fingerprint {
                offset = previous.offset
            }
            let start = max(offset, end - min(end, Self.limit))
            guard end > start, let data = Self.read(file, start: start, count: end - start) else { continue }

            let text = String(decoding: data, as: UTF8.self)
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                let found = String(text[range])
                if let revision, revision != found { return nil }
                revision = found
            }
        }
        return revision.map { $0 != installed }
    }

    private static func logs(in directory: URL, prefix: String) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []
        return files.filter { $0.pathExtension == "log" && $0.lastPathComponent.hasPrefix(prefix) }
    }

    private static func openRegularFile(_ url: URL) -> (FileHandle, Identity)? {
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
        return (file, Identity(device: UInt64(truncatingIfNeeded: info.st_dev), inode: UInt64(info.st_ino)))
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

    private static func marker(_ file: FileHandle, end: UInt64) -> Int? {
        let size = min(end, 64)
        return size == 0 ? Data().hashValue : read(file, start: end - size, count: size)?.hashValue
    }

    private static func readRevision(_ url: URL) -> String? {
        guard let (file, _) = openRegularFile(url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 513), data.count <= 512,
              let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              value.range(of: revisionPattern, options: .regularExpression) != nil
        else { return nil }
        return value
    }
}
