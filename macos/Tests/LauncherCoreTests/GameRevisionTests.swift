import Foundation
import XCTest
@testable import LauncherCore

final class GameRevisionTests: XCTestCase {
    private var bin: URL!
    private let files = FileManager.default

    override func setUpWithError() throws {
        bin = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: bin.appendingPathComponent("Logs"), withIntermediateDirectories: true)
        try write("r100.Test_Live\n", to: "revision.dat")
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: bin)
    }

    private func write(_ value: String, to path: String) throws {
        try Data(value.utf8).write(to: bin.appendingPathComponent(path))
    }

    private func append(_ value: String, to path: String) throws {
        let file = try FileHandle(forWritingTo: bin.appendingPathComponent(path))
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: Data(value.utf8))
    }

    private func marker(_ number: Int) -> String {
        "UrlPrefix=https://example.invalid/patch/V_r\(number).Test_Live/LatestBuild\n"
    }

    func testLoginReadyOnlyAfterFreshPatchCompletion() throws {
        try write("12/18/26 15:30:01 [STAT] CLIENT          Patched  ()\n", to: "WizardClient.log")
        let revision = GameRevision(bin: bin, game: .wizardUS)
        XCTAssertFalse(revision.loginReady())
        // A new client session replaces the log.
        try write("12/18/26 15:41:35 [DBGM] CORE_SEER  Window name = Wizard101\n", to: "WizardClient.log")
        XCTAssertFalse(revision.loginReady())
        try append("12/18/26 15:42:01 [STAT] CORE_PATCH_SYS  Patcher stopped\n", to: "WizardClient.log")
        XCTAssertFalse(revision.loginReady())
        try append("12/18/26 15:42:01 [STAT] CLIENT          Patched  ()\n", to: "WizardClient.log")
        XCTAssertTrue(revision.loginReady())
    }

    func testReadyRequiresCompleteFreshLineAndUniqueStream() throws {
        let path = "WizardClient.log"
        try write("CLIENT ", to: path)
        let revision = GameRevision(bin: bin, game: .wizardUS)
        try append("Patched ()\n", to: path)
        XCTAssertFalse(revision.loginReady())
        try append("CLIENT Patched ()", to: path)
        XCTAssertFalse(revision.loginReady())
        try append("\n", to: path)
        XCTAssertTrue(revision.loginReady())
        try write("CLIENT Patched ()\n", to: "WizardClient_001.log")
        XCTAssertFalse(revision.loginReady())
    }

    func testCopiedOldLogCannotEstablishReadiness() throws {
        try write("CLIENT Patched ()\n", to: "WizardClient.log")
        let revision = GameRevision(bin: bin, game: .wizardUS)
        try files.copyItem(at: bin.appendingPathComponent("WizardClient.log"),
                           to: bin.appendingPathComponent("WizardClient_001.log"))
        XCTAssertFalse(revision.loginReady())
        try append("CLIENT Patched ()\n", to: "WizardClient_001.log")
        XCTAssertTrue(revision.loginReady())
    }

    func testPirateReadinessRequiresVerifiedMarker() throws {
        let revision = GameRevision(bin: bin, game: .pirateUS)
        let path = "Logs/Captains_188.log"
        try write("CLIENT Patched ()\n", to: path)
        XCTAssertFalse(revision.loginReady())
        try append("CLIENTPATCHER ClientPatcher.cpp 0684 [0] All patching completed.\n", to: path)
        XCTAssertFalse(revision.loginReady())
        try append("Pirate Pirate.cpp 0376 [0] About to initialize graphical client.\n", to: path)
        XCTAssertFalse(revision.loginReady())
        try append("PATCHLIST PatchList.cpp 0042 [0] CharacterCreation: completed patching.\n", to: path)
        XCTAssertTrue(revision.loginReady())
        try append("LOGIN RESPONSE: Error=0\n", to: path)
        XCTAssertFalse(revision.loginReady())
        let next = GameRevision(bin: bin, game: .pirateUS)
        XCTAssertFalse(next.loginReady())
        try append("PATCHLIST CharacterCreation: completed patching.\n", to: path)
        XCTAssertFalse(next.loginReady())
    }

    func testIgnoresExistingAndRenamedLogsUntilNewBytesAppear() throws {
        try write(marker(200), to: "Logs/Captains.log")
        let revision = GameRevision(bin: bin, game: .pirateUS)
        XCTAssertNil(revision.needsUpdate())

        try files.moveItem(at: bin.appendingPathComponent("Logs/Captains.log"),
                           to: bin.appendingPathComponent("Logs/Captains_001.log"))
        XCTAssertNil(revision.needsUpdate())

        try write(marker(100), to: "Logs/Captains_002.log")
        XCTAssertEqual(revision.needsUpdate(), false)
        try append(marker(200), to: "Logs/Captains_001.log")
        XCTAssertNil(revision.needsUpdate())
    }

    func testDetectsWizardAppendTruncationAndReplacement() throws {
        let path = "WizardClient001.log"
        try write(String(repeating: "old\n", count: 100), to: path)
        let revision = GameRevision(bin: bin, game: .wizardUS)
        try append(marker(200), to: path)
        XCTAssertEqual(revision.needsUpdate(), true)

        try write(marker(100), to: path)
        XCTAssertEqual(revision.needsUpdate(), false)

        try Data((String(repeating: "new\n", count: 150) + marker(200)).utf8)
            .write(to: bin.appendingPathComponent(path), options: .atomic)
        XCTAssertEqual(revision.needsUpdate(), true)
    }

    func testLimitsTailAndTreatsConflictingMarkersAsUnknown() throws {
        let revision = GameRevision(bin: bin, game: .wizardUS)
        try write(marker(200) + String(repeating: "x\n", count: 140_000), to: "WizardClient.log")
        XCTAssertNil(revision.needsUpdate())

        try append(marker(100) + marker(100), to: "WizardClient.log")
        XCTAssertEqual(revision.needsUpdate(), false)
        try append(marker(200), to: "WizardClient.log")
        XCTAssertNil(revision.needsUpdate())
    }

    func testRejectsSymlinkedLogsAndRevision() throws {
        try write(marker(200), to: "unrelated.log")
        let revision = GameRevision(bin: bin, game: .wizardUS)
        try files.createSymbolicLink(at: bin.appendingPathComponent("WizardClient.log"),
                                     withDestinationURL: bin.appendingPathComponent("unrelated.log"))
        XCTAssertNil(revision.needsUpdate())

        try files.moveItem(at: bin.appendingPathComponent("revision.dat"),
                           to: bin.appendingPathComponent("unrelated.dat"))
        try files.createSymbolicLink(at: bin.appendingPathComponent("revision.dat"),
                                     withDestinationURL: bin.appendingPathComponent("unrelated.dat"))
        let missingInstalled = GameRevision(bin: bin, game: .wizardUS)
        try write(marker(200), to: "WizardClient002.log")
        XCTAssertNil(missingInstalled.needsUpdate())
    }
}
