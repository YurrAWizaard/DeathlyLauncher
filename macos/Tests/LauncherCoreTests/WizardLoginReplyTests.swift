import Foundation
import XCTest
@testable import LauncherCore

final class WizardLoginReplyTests: XCTestCase {
    private var directory: URL!
    private var log: URL { directory.appendingPathComponent("WizardClient.log") }
    private let success = "12/18/26 14:54:27 [STAT] LoginWindow LOGIN RESPONSE: Error=0\r\n"

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func append(_ text: String) throws {
        let file = try FileHandle(forWritingTo: log)
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: Data(text.utf8))
    }

    func testRequiresFreshCompleteReply() throws {
        try Data(success.utf8).write(to: log)
        let reply = try XCTUnwrap(WizardLoginReply(log: log))
        XCTAssertNil(reply.result())

        try append(String(success.dropLast())) // CRLF is one Character.
        XCTAssertNil(reply.result())
        try append("\r\n")
        XCTAssertEqual(reply.result(), .accepted)
    }

    func testIgnoresLineThatBeganBeforeSnapshot() throws {
        try Data("LOGIN RESPONSE:".utf8).write(to: log)
        let reply = try XCTUnwrap(WizardLoginReply(log: log))
        try append(" Error=0\n")
        XCTAssertNil(reply.result())
        try append("LOGIN RESPONSE: Error=0\n")
        XCTAssertEqual(reply.result(), .accepted)
    }

    func testNonzeroResponseIsRefusedEvenAfterSuccess() throws {
        for refusal in ["LOGIN RESPONSE: Error=3", "LOGIN RESPONSE: Error=12"] {
            try Data().write(to: log)
            let reply = try XCTUnwrap(WizardLoginReply(log: log))
            try append(refusal + "\n" + success)
            XCTAssertEqual(reply.result(), .refused)
        }
    }

    func testOutOfDateTakesPrecedence() throws {
        try Data().write(to: log)
        let reply = try XCTUnwrap(WizardLoginReply(log: log))
        try append("LOGIN RESPONSE: Error=5\nThe client is out of date.\n")
        XCTAssertEqual(reply.result(), .outdated)
    }

    func testUnrelatedLoginLinesAreUnknown() throws {
        try Data().write(to: log)
        let reply = try XCTUnwrap(WizardLoginReply(log: log))
        try append("[STAT] MessageManager Protocol Type: LOGIN : Login Server Messages\n[WARN] Login screen loaded\n")
        XCTAssertNil(reply.result())
    }

    func testRejectsRewrittenBoundaryAndReplacement() throws {
        try Data("old\n".utf8).write(to: log)
        let reply = try XCTUnwrap(WizardLoginReply(log: log))
        try Data(("new\n" + success).utf8).write(to: log)
        XCTAssertNil(reply.result())

        try Data(("old\n" + success).utf8).write(to: log, options: .atomic)
        XCTAssertNil(reply.result())
    }

    func testNumberedFamilyAndRenamePreserveFreshBoundary() throws {
        for game in [GameVersion.wizardUS, .pirateUS] {
            let bin = directory.appendingPathComponent(game == .wizardUS ? "wizard" : "pirate")
            let logs = game == .wizardUS ? bin : bin.appendingPathComponent("Logs")
            let prefix = game == .wizardUS ? "WizardClient" : "Captains"
            try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
            let original = logs.appendingPathComponent(prefix + "_100.log")
            let rotated = logs.appendingPathComponent(prefix + "_101.log")
            try Data(success.utf8).write(to: original)
            let reply = try XCTUnwrap(WizardLoginReply(bin: bin, game: game))
            try FileManager.default.moveItem(at: original, to: rotated)
            XCTAssertNil(reply.result())
            let file = try FileHandle(forWritingTo: rotated)
            defer { try? file.close() }
            try file.seekToEnd()
            try file.write(contentsOf: Data(success.utf8))
            XCTAssertEqual(reply.result(), .accepted)
        }
    }

    func testFamilyRejectsConflictingStreamsAndUnattributableReplacement() throws {
        let second = directory.appendingPathComponent("WizardClient_002.log")
        try Data().write(to: log)
        try Data().write(to: second)
        let reply = try XCTUnwrap(WizardLoginReply(bin: directory, game: .wizardUS))
        try append(success)
        XCTAssertEqual(reply.result(), .accepted)
        try Data("LOGIN RESPONSE: Error=3\n".utf8).write(to: second)
        XCTAssertNil(reply.result())
        try Data().write(to: second)
        let replacement = try XCTUnwrap(WizardLoginReply(bin: directory, game: .wizardUS))
        try Data(success.utf8).write(to: second, options: .atomic)
        XCTAssertNil(replacement.result())
    }

    func testFamilyRequiresExistingLogBeforeSubmission() {
        XCTAssertNil(WizardLoginReply(bin: directory, game: .wizardUS))
        XCTAssertNil(WizardLoginReply(bin: directory, game: .pirateUS))
    }

    func testMissingDirectoryAndSymlinkAreUnknown() throws {
        XCTAssertNil(WizardLoginReply(log: log))
        XCTAssertNil(WizardLoginReply(log: directory))
        let destination = directory.appendingPathComponent("original")
        try Data(success.utf8).write(to: destination)
        try FileManager.default.createSymbolicLink(at: log, withDestinationURL: destination)
        XCTAssertNil(WizardLoginReply(log: log))
    }
}
