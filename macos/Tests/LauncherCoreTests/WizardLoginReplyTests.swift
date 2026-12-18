import Foundation
import XCTest
@testable import LauncherCore

final class WizardLoginReplyTests: XCTestCase {
    private var directory: URL!
    private var log: URL { directory.appendingPathComponent("WizardLauncher.Log.txt") }
    private let success = "12:34:56 MSG_USER_AUTHEN_RSP: Success. Paying=0\r\n"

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
        try Data("MSG_USER_AUTHEN_RSP:".utf8).write(to: log)
        let reply = try XCTUnwrap(WizardLoginReply(log: log))
        try append(" Success\n")
        XCTAssertNil(reply.result())
        try append("MSG_USER_VALIDATE_RSP: Success\n")
        XCTAssertEqual(reply.result(), .accepted)
    }

    func testRefusalOrWarningTakesPrecedenceOverSuccess() throws {
        for refusal in ["MSG_USER_VALIDATE_RSP: Incorrect password", "Login warning: account locked", "Suspicious login attempt",
                        "MSG_USER_AUTHEN_RSP: Success with warning"] {
            try Data().write(to: log)
            let reply = try XCTUnwrap(WizardLoginReply(log: log))
            try append(success + refusal + "\n")
            XCTAssertEqual(reply.result(), .refused)
        }
    }

    func testAmbiguousResponseAndOversizedAppendAreUnknown() throws {
        try Data().write(to: log)
        let reply = try XCTUnwrap(WizardLoginReply(log: log))
        try append(success + "MSG_USER_AUTHEN_RSP: \n")
        XCTAssertNil(reply.result())
        try append(String(repeating: "x", count: 64 * 1024))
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

    func testMissingDirectoryAndSymlinkAreUnknown() throws {
        XCTAssertNil(WizardLoginReply(log: log))
        XCTAssertNil(WizardLoginReply(log: directory))
        let destination = directory.appendingPathComponent("original")
        try Data(success.utf8).write(to: destination)
        try FileManager.default.createSymbolicLink(at: log, withDestinationURL: destination)
        XCTAssertNil(WizardLoginReply(log: log))
    }
}
