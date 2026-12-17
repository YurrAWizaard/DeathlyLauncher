import Foundation
import XCTest
@testable import LauncherCore

final class LoggingTests: XCTestCase {
    private var directory: URL!
    private let formatter = ISO8601DateFormatter()

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testRecordsRestrictedMessagesAndKeepsRecentActivity() throws {
        let logs = directory.appendingPathComponent("logs", isDirectory: true)
        let logger = LauncherLogger(directory: logs, activityLimit: 2)
        let date = try XCTUnwrap(formatter.date(from: "2025-02-14T20:00:00Z"))
        XCTAssertTrue(logger.record(.launcherReady, at: date))
        XCTAssertTrue(logger.record(.settingsLoaded, level: .debug, at: date))
        XCTAssertTrue(logger.record(.passwordUnavailable, level: .warning, at: date))
        XCTAssertTrue(logger.record(.settingsSaveFailed, level: .error, at: date))
        XCTAssertEqual(logger.recentActivity.map(\.message), [.passwordUnavailable, .settingsSaveFailed])
        XCTAssertEqual(logger.recentActivity.map(\.level), [.warning, .error])

        let file = logs.appendingPathComponent("launcher-2025-02-14.log")
        let contents = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(contents.split(separator: "\n").map(String.init), [
            "2025-02-14T20:00:00.000Z [INFO] Ready.",
            "2025-02-14T20:00:00.000Z [DEBUG] Settings loaded.",
            "2025-02-14T20:00:00.000Z [WARN] The saved password is unavailable.",
            "2025-02-14T20:00:00.000Z [ERROR] Settings could not be saved."
        ])
        let manager = FileManager.default
        XCTAssertEqual(try manager.attributesOfItem(atPath: logs.path)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
    }

    func testRetainsFourteenUTCDaysAndOnlyPrunesDailyLogs() throws {
        let logger = LauncherLogger(directory: directory)
        let oldestRetained = directory.appendingPathComponent("launcher-2025-02-02.log")
        let expired = directory.appendingPathComponent("launcher-2025-02-01.log")
        let invalid = directory.appendingPathComponent("launcher-2025-01-99.log")
        let unrelated = directory.appendingPathComponent("other-2025-02-01.log")
        let future = directory.appendingPathComponent("launcher-2025-02-16.log")
        for file in [oldestRetained, expired, invalid, unrelated, future] {
            try Data().write(to: file)
        }
        let date = try XCTUnwrap(formatter.date(from: "2025-02-15T23:59:00Z"))
        XCTAssertTrue(logger.record(.launcherReady, at: date))
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(Set(files), [
            oldestRetained.lastPathComponent, invalid.lastPathComponent, unrelated.lastPathComponent,
            future.lastPathComponent, "launcher-2025-02-15.log"
        ])
        XCTAssertTrue(logger.record(.launcherReady, at: date.addingTimeInterval(120)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldestRetained.path))
    }

    func testActivitySurvivesLogWriteFailureAndSymlinkTargetIsUntouched() throws {
        let logger = LauncherLogger(directory: directory)
        let date = try XCTUnwrap(formatter.date(from: "2025-02-14T20:00:00Z"))
        let target = directory.appendingPathComponent("local-file")
        let original = Data("untouched".utf8)
        try original.write(to: target)
        try FileManager.default.createSymbolicLink(
            at: directory.appendingPathComponent("launcher-2025-02-14.log"), withDestinationURL: target
        )
        XCTAssertFalse(logger.record(.launcherReady, at: date))
        XCTAssertEqual(logger.recentActivity.map(\.message), [.launcherReady])
        XCTAssertEqual(try Data(contentsOf: target), original)
    }
}
