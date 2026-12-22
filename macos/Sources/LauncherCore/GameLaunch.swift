import Foundation
#if os(macOS)
import Security
#endif

public struct GameLaunch: Sendable {
    public let game: GameVersion
    public let app: URL
    public let runner: URL
    public let bin: URL
    public let client: String
    public let arguments: [String]
    public let bundleID: String
    private let wineOptions: [String]
    private let guestRoot: String

    public init?(game: GameVersion, app: URL, support: URL = .applicationSupportDirectory) {
        guard game.hasOfficialMacClient else { return nil }
        self.game = game
        self.app = app
        let pirate = game == .pirateUS
        bundleID = pirate ? "com.codeweavers.pirate101" : "com.kingsisle.wizard101"
        let product = game.game.lowercased()
        runner = app.appendingPathComponent("Contents/SharedSupport/\(product)/bin/wine")
        let bottle = support.appendingPathComponent("\(game.game)/Bottles/" + (pirate ? "pirate101_64" : "wizard101"))
        let relative = "ProgramData/KingsIsle Entertainment/\(game.game)/Bin"
        bin = bottle.appendingPathComponent("drive_c/\(relative)", isDirectory: true)
        guestRoot = "C:\\ProgramData\\KingsIsle Entertainment\\\(game.game)"
        let guest = guestRoot + "\\Bin"
        client = pirate ? "Pirate.exe" : "WizardGraphicalClient.exe"
        // Both commands already supply Windows paths. Otherwise Wine turns
        // the locale "English" into the path of the game's English folder.
        wineOptions = ["--bottle", bottle.path, "--scope", "private", "--no-update", "--workdir"]
        arguments = wineOptions + [guest, "--no-convert", "--cx-app", guest + "\\" + client, "--",
                                   "-L", "login.us.\(product).com", "12000", "-A", "English"]
    }

    func helperArguments(executable: String) -> [String] {
        wineOptions + [guestRoot, "--no-convert", "--cx-app", executable, "--", game.rawValue]
    }

    #if os(macOS)
    public func verifiedPublisher() -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let policy = "anchor apple generic and certificate leaf[subject.OU] = \"2C6PJVJ4XC\" and identifier \"\(bundleID)\""
        guard Bundle(url: app)?.bundleIdentifier == bundleID,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(policy as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    func start(input: FileHandle) throws -> Process {
        let binary = bin.appendingPathComponent(client)
        guard runner.resolvingSymlinksInPath().path.hasPrefix(app.path + "/Contents/SharedSupport/"),
              FileManager.default.isExecutableFile(atPath: runner.path),
              (try? binary.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              binary.resolvingSymlinksInPath().path == binary.path else { throw CocoaError(.fileNoSuchFile) }
        let process = Process()
        process.executableURL = runner
        process.currentDirectoryURL = bin
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return process
    }
    #endif
}

/// Preserve the order in which checkboxes were selected, even across games.
public enum LaunchQueue {
    public static func ordered(_ ids: [UUID], games: [UUID: GameVersion], running: Set<UUID>) -> [(UUID, GameVersion)] {
        var seen = running
        return ids.compactMap { id in
            guard seen.insert(id).inserted, let game = games[id], game.hasOfficialMacClient else { return nil }
            return (id, game)
        }
    }
}
