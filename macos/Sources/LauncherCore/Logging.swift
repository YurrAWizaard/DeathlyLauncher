import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public enum LogLevel: String, Sendable {
    case fatal = "FATAL"
    case error = "ERROR"
    case warning = "WARN"
    case info = "INFO"
    case debug = "DEBUG"
}

public enum LogMessage: String, Sendable {
    case launcherReady = "Ready."
    case settingsLoaded = "Settings loaded."
    case settingsCorrupt = "Saved settings could not be decoded."
    case settingsReadFailed = "Saved settings could not be read."
    case settingsSaved = "Settings saved."
    case settingsSaveFailed = "Settings could not be saved."
    case accountsReadFailed = "Saved accounts could not be read."
    case accountSaved = "Account saved."
    case accountSaveFailed = "Account could not be saved."
    case accountRemoved = "Account removed."
    case accountRemovalFailed = "Account could not be removed."
    case passwordUnavailable = "The saved password is unavailable."
    case installSelected = "Game install selected."
    case installRejected = "The selected app could not be verified."
    case eventsCacheUnreadable = "The saved guild events could not be read."
    case eventsCacheUnwritable = "The guild events cache could not be saved."
    case eventsOffline = "Guild events are unavailable while offline."
    case eventsTimedOut = "The guild events request timed out."
    case eventsInvalidResponse = "The guild events service returned an invalid response."
    case eventsRequestFailed = "The guild events request failed."
    case discordMembershipLost = "Deathly Gold membership could not be verified. Sign in again to restore your appearance."
    case discordMembershipUnknown = "Discord membership could not be checked. Your saved appearance is still active."
    case discordCheckFailed = "Discord sign-in could not be checked."
    case updateCheckFailed = "Could not check for launcher updates."
    case updateDownloadStarted = "Downloading launcher update..."
    case updateInstallFailed = "The launcher update failed. Your current version is still installed."
    case gameLoginStarted = "Automatic sign-in started."
    case gameLoginAccepted = "Automatic sign-in accepted."
    case gameLoginOutdated = "Automatic sign-in stopped: the client is out of date."
    case gameLoginKeychain = "Automatic sign-in skipped: the saved credentials could not be prepared."
    case gameLoginLogUnavailable = "Automatic sign-in stopped: the client log was unavailable."
    case gameLoginUnverified = "Automatic sign-in stopped: the game window or helper could not be verified."
    case gameLoginStopped = "Automatic sign-in stopped: no single ready login window was found."
    case gameLoginRefused = "Automatic sign-in was refused by the login server."
    case gameLoginUnconfirmed = "Automatic sign-in result was not confirmed."
    case gameLoginManual = "Automatic sign-in unavailable. Manual sign-in used."
}

public struct ActivityEntry: Equatable, Sendable {
    public let date: Date
    public let level: LogLevel
    public let message: LogMessage
}

public final class LauncherLogger: @unchecked Sendable {
    public let directory: URL
    private let activityLimit: Int
    private let lock = NSLock()
    private let dayFormatter: DateFormatter
    private let timestampFormatter = ISO8601DateFormatter()
    private var activity: [ActivityEntry] = []
    private var lastPrunedDay: String?

    public init(directory: URL, activityLimit: Int = 100) {
        self.directory = directory
        self.activityLimit = max(0, activityLimit)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        dayFormatter = formatter
        timestampFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    public var recentActivity: [ActivityEntry] {
        lock.lock()
        defer { lock.unlock() }
        return activity
    }

    /// Returns whether the entry was saved to disk. Activity remains available when a write fails.
    @discardableResult
    public func record(_ message: LogMessage, level: LogLevel = .info, at date: Date = Date()) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if level != .debug, activityLimit > 0 {
            activity.append(ActivityEntry(date: date, level: level, message: message))
            if activity.count > activityLimit {
                activity.removeFirst()
            }
        }
        do {
            let manager = FileManager.default
            try manager.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            let day = dayFormatter.string(from: date)
            let file = directory.appendingPathComponent("launcher-\(day).log")
            let line = "\(timestampFormatter.string(from: date)) [\(level.rawValue)] \(message.rawValue)\n"
            guard try append(Data(line.utf8), to: file) else { return false }
            if lastPrunedDay != day {
                // Retention failure should not hide a successful log write.
                if (try? prune(on: date)) != nil {
                    lastPrunedDay = day
                }
            }
            return true
        } catch {
            return false
        }
    }

    private func append(_ data: Data, to file: URL) throws -> Bool {
        let descriptor = file.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        }
        guard descriptor >= 0 else { return false }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var attributes = stat()
        guard fstat(descriptor, &attributes) == 0,
              attributes.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            return false
        }
        try handle.write(contentsOf: data)
        return true
    }

    private func prune(on date: Date) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = dayFormatter.timeZone
        guard let oldestDay = calendar.date(byAdding: .day, value: -13, to: calendar.startOfDay(for: date)) else {
            return
        }
        let manager = FileManager.default
        let files = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey])
        for file in files {
            let name = file.lastPathComponent
            guard name.hasPrefix("launcher-"), name.hasSuffix(".log") else { continue }
            let day = String(name.dropFirst("launcher-".count).dropLast(".log".count))
            guard let dayDate = dayFormatter.date(from: day),
                  dayFormatter.string(from: dayDate) == day,
                  dayDate < oldestDay,
                  try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            try manager.removeItem(at: file)
        }
    }
}
