import Foundation

/// Reads only complete lines appended after the launcher log was captured.
struct WizardLoginReply: Sendable {
    enum Result: Equatable {
        case accepted
        case refused
    }

    private struct Identity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let birthSeconds: Int
        let birthNanoseconds: Int
    }

    private static let limit: UInt64 = 64 * 1024
    private let log: URL
    private let identity: Identity
    private let offset: UInt64
    private let boundary: Data

    init?(log: URL) {
        guard let (file, identity) = Self.openRegularFile(log) else { return nil }
        defer { try? file.close() }
        guard let offset = try? file.seekToEnd(),
              let boundary = Self.marker(file, end: offset) else { return nil }
        self.log = log
        self.identity = identity
        self.offset = offset
        self.boundary = boundary
    }

    func result() -> Result? {
        guard let (file, currentIdentity) = Self.openRegularFile(log) else { return nil }
        defer { try? file.close() }
        guard currentIdentity == identity, let end = try? file.seekToEnd(),
              end > offset, end - offset <= Self.limit,
              Self.marker(file, end: offset) == boundary,
              let appended = Self.read(file, start: offset, count: end - offset),
              let (currentFile, confirmedIdentity) = Self.openRegularFile(log) else { return nil }
        defer { try? currentFile.close() }
        guard confirmedIdentity == identity, let confirmedEnd = try? currentFile.seekToEnd(),
              confirmedEnd >= end,
              Self.marker(currentFile, end: offset) == boundary else { return nil }

        var lines = appended.split(separator: 0x0a, omittingEmptySubsequences: false)
        lines.removeLast() // The final segment has no terminating newline.
        if let last = boundary.last, last != 0x0a, !lines.isEmpty {
            lines.removeFirst() // This line began before submission.
        }

        var accepted = false
        var ambiguous = false
        for bytes in lines {
            guard let line = String(data: Data(bytes), encoding: .utf8) else { return nil }
            let lower = line.lowercased()
            if lower.contains("suspicious login") || lower.contains("suspicious sign-in") ||
                (lower.contains("warning") && (lower.contains("login") || lower.contains("sign-in"))) {
                return .refused
            }
            let markers = ["msg_user_authen_rsp:", "msg_user_validate_rsp:"]
            let markersFound = markers.flatMap { marker in
                lower.components(separatedBy: marker).dropFirst()
            }
            guard !markersFound.isEmpty else { continue }
            guard markersFound.count == 1, let payload = markersFound.first else {
                ambiguous = true
                continue
            }
            let answer = payload.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !answer.isEmpty else {
                ambiguous = true
                continue
            }
            if answer.range(of: #"^success\.?([ \t]+paying=[01])?$"#, options: .regularExpression) != nil {
                accepted = true
            } else {
                return .refused
            }
        }
        return accepted && !ambiguous ? .accepted : nil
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
            guard let data = try file.read(upToCount: Int(count)),
                  data.count == Int(count) else { return nil }
            return data
        } catch {
            return nil
        }
    }
}
