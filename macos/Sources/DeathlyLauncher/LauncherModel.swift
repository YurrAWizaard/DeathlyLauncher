#if os(macOS)
import AppKit
import LauncherCore
import SwiftUI

struct LauncherActivity: Identifiable {
    let id = UUID()
    let date = Date()
    let level: LogLevel
    let message: String
}

enum LauncherSheet: Identifiable {
    case closeGame(Account), closeGames
    case settings, account(Account?), password(Account), remove(Account), unlock, gold

    var id: String {
        switch self {
        case .closeGame(let account): "close-\(account.id)"
        case .closeGames: "close-all"
        case .settings: "settings"
        case .account(let account): account?.id.uuidString ?? "add"
        case .password(let account): "password-\(account.id)"
        case .remove(let account): "remove-\(account.id)"
        case .unlock: "unlock"
        case .gold: "gold"
        }
    }
}

@MainActor
final class LauncherModel: ObservableObject {
    static let invite = URL(string: "https://discord.gg/deathlywizards")!
    static let closeUnavailable = "No verified games are available to close."

    @Published var sheet: LauncherSheet?
    @Published private(set) var settings = LauncherSettings()
    @Published private(set) var accounts: [Account] = []
    @Published private(set) var passwordStatus: [UUID: AccountPasswordStatus] = [:]
    @Published private(set) var events: [GuildEvent] = []
    @Published private(set) var eventsLoading = true
    @Published private(set) var activity: [LauncherActivity] = []
    @Published private(set) var theme = GoldTheme()
    @Published private(set) var goldUnlocked = false
    @Published private(set) var loading = true
    @Published private(set) var settingsWritable = true
    @Published private(set) var accountsWritable = true
    @Published var showsActivity = false
    @Published var showsEvents = false

    let directory: URL
    let screenshots: URL?
    let supportsPasswordStorage: Bool
    let hasLoginHelper: Bool
    private let settingsStore: SettingsStore
    private let accountStore: AccountStore
    private let themeStore: GoldThemeStore
    private let logger: LauncherLogger
    private let eventsStore: EventsStore
    private let goldService: DiscordGoldService
    private var started = false
    private lazy var defaultDockIcon = NSApplication.shared.applicationIconImage

    init(screenshots: URL? = nil) {
        let directory = screenshots == nil
            ? URL.applicationSupportDirectory.appendingPathComponent("DeathlyLauncher", isDirectory: true)
            : FileManager.default.temporaryDirectory.appendingPathComponent("DeathlyLauncher-fixtures-\(UUID())", isDirectory: true)
        let keychain = KeychainSecretStore.forApplication()
        supportsPasswordStorage = screenshots != nil || keychain.supportsPasswordStorage
        let secrets: any SecretStore = screenshots == nil ? keychain : FixtureSecrets()
        self.directory = directory
        self.screenshots = screenshots
        hasLoginHelper = screenshots != nil || GameLogin.available
        settingsStore = SettingsStore(directory: directory)
        accountStore = AccountStore(directory: directory, secrets: secrets)
        themeStore = GoldThemeStore(directory: directory)
        logger = LauncherLogger(directory: directory.appendingPathComponent("Logs", isDirectory: true))
        eventsStore = EventsStore(cacheURL: directory.appendingPathComponent("events.json"))
        goldService = DiscordGoldService(directory: directory, secrets: secrets)
    }

    var effectiveTheme: GoldTheme { theme.effective(unlocked: goldUnlocked) }
    var logo: NSImage? { effectiveLogo ?? bundledLogo }

    private lazy var bundledLogo: NSImage? = {
        if let bundled = Bundle.main.url(forResource: "DeathlyLogo", withExtension: "png") {
            return NSImage(contentsOf: bundled)
        }
        #if DEBUG
        if screenshots != nil {
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            return NSImage(contentsOf: root.appendingPathComponent("Assets/DeathlyLogo.png"))
                ?? NSImage(contentsOf: root.deletingLastPathComponent().appendingPathComponent("Assets/DeathlyLogo.png"))
        }
        #endif
        return nil
    }()

    @Published private(set) var backgroundImage: NSImage?
    @Published private var effectiveLogo: NSImage?

    var selected: [UUID] {
        let available = Set(accounts.filter { passwordStatus[$0.id] == .available }.map(\.id))
        return settings.selectedAccountIDs.filter { available.contains($0) }
    }

    func start() async {
        guard !started else { return }
        started = true
        guard screenshots == nil else {
            loading = false
            eventsLoading = false
            return
        }
        await loadLocalData()
        async let events: Void = refreshEvents()
        async let membership: Void = refreshMembership()
        async let passwords: Void = refreshPasswordStatuses()
        _ = await (events, membership, passwords)
    }

    private func loadLocalData() async {
        let settingsStore = self.settingsStore
        let accountStore = self.accountStore
        let themeStore = self.themeStore
        let result = await Task.detached {
            (
                Result { try settingsStore.load() },
                Result { try accountStore.load() },
                Result { try themeStore.load() }
            )
        }.value
        record(.launcherReady)
        switch result.0 {
        case .success(let stored):
            if let stored { settings = stored } else { sheet = .settings }
        case .failure(let error):
            settingsWritable = false
            record((error as? SettingsStoreError) == .corrupt ? .settingsCorrupt : .settingsReadFailed, .error)
        }
        switch result.1 {
        case .success(let stored): accounts = stored
        case .failure:
            accountsWritable = false
            record(.accountsReadFailed, .error)
        }
        switch result.2 {
        case .success(let saved): theme = saved ?? GoldTheme()
        case .failure: report("The saved Deathly Gold appearance could not be loaded.", .warning)
        }
        loading = false
    }

    private func refreshPasswordStatuses() async {
        let store = accountStore
        let ids = accounts.map(\.id)
        passwordStatus = await Task.detached {
            Dictionary(uniqueKeysWithValues: ids.map { ($0, (try? store.passwordStatus(for: $0)) ?? .inaccessible) })
        }.value
    }

    private func refreshEvents() async {
        let result = await eventsStore.refresh()
        events = result.events
        eventsLoading = false
        for warning in result.warnings {
            let message: LogMessage
            switch warning {
            case .cacheUnreadable: message = .eventsCacheUnreadable
            case .cacheUnwritable: message = .eventsCacheUnwritable
            case .offline: message = .eventsOffline
            case .timedOut: message = .eventsTimedOut
            case .invalidResponse: message = .eventsInvalidResponse
            case .requestFailed: message = .eventsRequestFailed
            }
            record(message, .warning)
        }
    }

    private func refreshMembership() async {
        do {
            goldUnlocked = try await goldService.state() != nil
            updateDockIcon()
            let result = try await goldService.recheck()
            if result == .revoked || result == .notMember {
                goldUnlocked = false
                updateDockIcon()
                record(.discordMembershipLost, .warning)
            } else if result == .unknown {
                record(.discordMembershipUnknown, .warning)
            }
        } catch {
            if let unlocked = try? await goldService.state() != nil {
                goldUnlocked = unlocked
                updateDockIcon()
            }
            record(.discordCheckFailed, .warning)
        }
    }

    func signIn() async -> String? {
        guard screenshots == nil else { return "Screenshot fixture. No browser was opened." }
        do {
            switch try await goldService.signIn() {
            case .member:
                try Task.checkCancellation()
                goldUnlocked = true
                updateDockIcon()
                return nil
            case .notMember: return "Join the Deathly Wizards Discord, then try again."
            case .unknown: return "Discord membership could not be verified. Try again later."
            }
        } catch DiscordCallbackError.denied {
            return "Discord sign-in was declined."
        } catch DiscordCallbackError.timedOut {
            return "Discord sign-in timed out. Try again."
        } catch DiscordCallbackError.portBusy {
            return "The Discord callback port is busy. Close other copies of DeathlyLauncher and try again."
        } catch DiscordGoldError.tokenRejected(let status) where status == 400 || status == 401 {
            return "Discord rejected sign-in. Try again after checking the app configuration."
        } catch is CancellationError {
            return "Discord sign-in was canceled."
        } catch {
            return "Could not connect to Discord. Try again."
        }
    }

    func saveTheme(_ newTheme: GoldTheme) throws {
        guard goldUnlocked else { return }
        try themeStore.save(newTheme)
        theme = newTheme
        updateDockIcon()
    }

    private func updateDockIcon() {
        effectiveLogo = effectiveTheme.logoImage.flatMap(NSImage.init(contentsOf:))
        backgroundImage = effectiveTheme.backgroundImage.flatMap(NSImage.init(contentsOf:))
        guard screenshots == nil else { return }
        let fallback = defaultDockIcon
        NSApplication.shared.applicationIconImage = logo ?? fallback
    }

    func saveSettings(_ next: LauncherSettings) throws {
        guard settingsWritable else { throw SettingsStoreError.readFailed }
        try settingsStore.save(next)
        settings = next
        record(.settingsSaved)
    }

    func setSelected(_ id: UUID, selected: Bool) {
        var next = settings
        if selected {
            guard passwordStatus[id] == .available else { return }
            next.selectedAccountIDs.append(id)
        } else {
            next.selectedAccountIDs.removeAll { $0 == id }
        }
        persistSelection(next)
    }

    var selectable: [UUID] { accounts.filter { passwordStatus[$0.id] == .available }.map(\.id) }

    func selectAll() {
        var next = settings
        if selected.count == selectable.count {
            next.selectedAccountIDs.removeAll()
        } else {
            let alreadySelected = Set(selected)
            next.selectedAccountIDs = selected + selectable.filter { !alreadySelected.contains($0) }
        }
        persistSelection(next)
    }

    private func persistSelection(_ newValue: LauncherSettings) {
        do { try saveSettings(newValue) }
        catch { record(.settingsSaveFailed, .error) }
    }

    func saveAccount(_ old: Account?, name: String, username: String, password: String, game: GameVersion) async throws {
        let store = accountStore
        do {
            accounts = try await Task.detached {
                if let old {
                    try store.edit(id: old.id, displayName: name, username: username, password: password, game: game)
                } else {
                    try store.add(displayName: name, username: username, password: password, game: game)
                }
                return try store.load()
            }.value
            await refreshPasswordStatuses()
            record(.accountSaved)
        } catch {
            record(.accountSaveFailed, .error)
            throw error
        }
    }

    func remove(_ account: Account) async throws {
        let store = accountStore
        do {
            accounts = try await Task.detached {
                try store.remove(id: account.id)
                return try store.load()
            }.value
            passwordStatus.removeValue(forKey: account.id)
            if settings.selectedAccountIDs.contains(account.id) { setSelected(account.id, selected: false) }
            record(.accountRemoved)
        } catch {
            record(.accountRemovalFailed, .error)
            throw error
        }
    }

    func reveal(_ account: Account) async throws -> String {
        let store = accountStore
        do { return try await Task.detached { try store.revealPassword(for: account.id) }.value }
        catch {
            passwordStatus[account.id] = (error as? AccountStoreError) == .missingPassword ? .missing : .inaccessible
            record(.passwordUnavailable, .warning)
            throw error
        }
    }

    @Published private(set) var isLaunching = false
    @Published private(set) var isClosing = false
    @Published private var running = Set<UUID>()
    var hasRunningGames: Bool { !running.isEmpty }
    func isRunning(_ id: UUID) -> Bool { running.contains(id) }
    #if DEBUG
    func prepareRunningFixture() {
        if screenshots != nil { running = Set(selected) }
    }
    #endif

    private var sessions: [UUID: GameSession] = [:]
    private let manualIDs: [GameVersion: UUID] = [.wizardUS: UUID(), .pirateUS: UUID()]
    private var pendingVerification = Set<GameVersion>()

    func closeGames() { close(Array(sessions.keys)) }
    func closeGame(_ id: UUID) { close([id]) }

    private func close(_ ids: [UUID]) {
        guard !isClosing, !isLaunching else { return }
        isClosing = true
        Task {
            defer { isClosing = false }
            await withTaskGroup(of: (UUID, Bool).self) { group in
                for id in ids {
                    guard let session = sessions[id] else { continue }
                    group.addTask { (id, await session.close()) }
                }
                for await (id, success) in group {
                    if success { forget(id) }
                    report(success ? "Game closed." : "Could not safely close the game. Close it manually.",
                           success ? .info : .warning)
                }
            }
        }
    }

    private func forget(_ id: UUID) {
        sessions[id] = nil
        running.remove(id)
    }

    func launchManually(_ game: GameVersion) {
        if let id = manualIDs[game] { begin([(id, game)]) }
    }

    var launchQueue: [(UUID, GameVersion)] {
        let games = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.game) })
        return LaunchQueue.ordered(selected, games: games, running: running)
    }

    func launch() {
        let queue = launchQueue
        if queue.count < selected.count { report("Skipped running or unsupported accounts.", .warning) }
        begin(queue)
    }

    private func begin(_ requests: [(UUID, GameVersion)]) {
        guard screenshots == nil, !isLaunching, !isClosing else { return }
        // Only accounts present at the time of the click may supply credentials.
        // Manual requests use separate IDs and never enter the sign-in path.
        let queued = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        let locations = settings.installLocations
        showsActivity = true
        isLaunching = true
        Task {
            defer { isLaunching = false }
            var blocked = Set<GameVersion>()
            for (id, game) in requests {
                guard !running.contains(id), !blocked.contains(game), !pendingVerification.contains(game) else {
                    report("\(game.label) skipped to avoid a duplicate launch.", .warning)
                    continue
                }
                let saved = locations[game]
                let account = queued[id]
                guard settings.installLocations[game] == saved,
                      manualIDs[game] == id || (account?.game == game && selected.contains(id)
                          && accounts.first(where: { $0.id == id }) == account) else {
                    report("Skipped \(game.label) because its account or install location changed.", .warning)
                    continue
                }
                let plan = await Task.detached { () -> GameLaunch? in
                    guard case let .candidate(url) = InstallDiscovery().status(for: game, saved: saved),
                          let plan = GameLaunch(game: game, app: url), plan.verifiedPublisher() else { return nil }
                    return plan
                }.value
                guard let plan else {
                    report("No verified \(game.label) installation. Check its location in Settings.", .warning)
                    blocked.insert(game)
                    continue
                }
                var quickAccount: Account?
                if let account {
                    if !account.permitsAutoLogin {
                        report("Sign-in is paused. Save the password again with Edit to resume.", .warning)
                    } else if !hasLoginHelper {
                        record(.gameLoginManual, .warning)
                    } else {
                        quickAccount = account
                    }
                }
                report(quickAccount == nil ? "Starting \(game.label) for manual sign-in." : "Starting \(game.label) for automatic sign-in.")
                switch await GameSession.launch(plan) {
                case .unavailable, .exited:
                    blocked.insert(game)
                    await official(plan, reason: "Direct start failed or the client exited immediately.")
                case .uncertain:
                    pendingVerification.insert(game)
                    report("Could not identify a unique \(game.label) client. Check for an open game before restarting DeathlyLauncher.", .warning)
                case .running(let session):
                    sessions[id] = session
                    running.insert(id)
                    if quickAccount != nil && !session.canAttributeLogin {
                        quickAccount = nil
                        report("Cannot isolate one \(game.game) client. Sign in manually.", .warning)
                    }
                    if quickAccount == nil { report("\(game.label) opened. Sign in manually.") }
                    // A shared log can only be attributed during this serialized launch.
                    if !sessions.values.contains(where: { $0 !== session && $0.plan.game == game }) {
                        var checked = false
                        var outdated = false
                        for _ in 0..<20 {
                            if session.terminated { break }
                            if let mismatch = await session.needsUpdate() {
                                checked = true
                                if mismatch {
                                    outdated = true
                                    blocked.insert(game)
                                    report("\(game.label) requires an update. Closing the new client.", .warning)
                                    if await session.close() {
                                        forget(id)
                                        await official(plan, reason: "Update required.")
                                    } else {
                                        report("Close the game manually before updating.", .warning)
                                    }
                                }
                                break
                            }
                            try? await Task.sleep(for: .milliseconds(500))
                        }
                        if outdated { quickAccount = nil }
                        // Quick sign-in repeats the version check after loading.
                        if !checked && !session.terminated && quickAccount == nil {
                            report("\(game.label) did not report a server version. If prompted to update, use its official launcher.", .warning)
                        }
                    }
                    if sessions[id] != nil { monitor(session, id: id) }
                    if let account = quickAccount, sessions[id] === session, !session.terminated {
                        let outcome = await quickSignIn(session, account: account, id: id, saved: saved)
                        if outcome == .outdated { blocked.insert(game) }
                    }
                }
            }
        }
    }

    private func quickSignIn(_ session: GameSession, account: Account, id: UUID, saved: URL?) async -> GameLogin.Outcome {
        let game = session.plan.game
        record(.gameLoginStarted)
        let result = await GameLogin.fill(session, account: account, store: accountStore,
            enabled: {
                self.selected.contains(account.id) && account.permitsAutoLogin
                    && self.accounts.contains(account) && self.settings.installLocations[game] == saved
                    && self.sessions[id] === session
            },
            report: { self.report($0) })
        if let refreshed = try? accountStore.load() { accounts = refreshed }
        switch result {
        case .accepted:
            record(.gameLoginAccepted)
            report("Signed in to \(game.game).")
        case .outdated:
            record(.gameLoginOutdated, .warning)
            report("\(game.game) requires an update. Closing the new client.", .warning)
            if await session.close() {
                forget(id)
                await official(session.plan, reason: "Update required.")
            } else {
                report("Close the game manually before updating.", .warning)
            }
        case .reservationFailed:
            report("Could not reserve a single sign-in attempt. Nothing was typed. Sign in manually.", .warning)
        case .keychain:
            record(.gameLoginKeychain, .warning)
            report("Could not prepare the saved credentials. Check Keychain access and the username using Reveal password. Sign in manually.", .warning)
        case .logUnavailable:
            record(.gameLoginLogUnavailable, .warning)
            report("Cannot read the \(game.game) client log. Sign in manually.", .warning)
        case .unverified:
            record(.gameLoginUnverified, .warning)
            report("The \(game.game) window or sign-in helper could not be verified. Nothing was typed. Sign in manually.", .warning)
        case .stopped:
            record(.gameLoginStopped, .warning)
            report("The \(game.game) login screen was not found, or more than one game window was open. Nothing was typed. Sign in manually.", .warning)
        case .refused:
            record(.gameLoginRefused, .warning)
            report("Login refused. Automatic sign-in is paused for this account. Check the password, then save it again with Edit to retry.", .warning)
        case .unknown:
            record(.gameLoginUnconfirmed, .warning)
            report("The sign-in result was not confirmed. Automatic sign-in is paused for this account. Finish in the game window, then save the password again with Edit to retry.", .warning)
        case .manual:
            record(.gameLoginManual, .warning)
            report("Automatic sign-in is unavailable. Sign in manually.", .warning)
        }
        return result
    }

    private func official(_ plan: GameLaunch, reason: String) async {
        guard await Task.detached(operation: { plan.verifiedPublisher() }).value else {
            report("The official app could not be verified. Check Settings.", .error)
            return
        }
        report("\(plan.game.label) \(reason) Opening the official launcher. Update and sign in there. Close games cannot control this launcher.", .warning)
        do {
            _ = try await NSWorkspace.shared.openApplication(at: plan.app, configuration: .init())
        } catch { report("The official launcher could not open. Check Settings.", .error) }
    }

    private func monitor(_ session: GameSession, id: UUID) {
        Task { [weak self] in
            while !session.terminated {
                try? await Task.sleep(for: .seconds(1))
                guard self?.sessions[id] === session else { return }
            }
            guard let self, self.sessions[id] === session else { return }
            self.forget(id)
            if !self.isClosing {
                self.report("\(session.plan.game.label) exited outside DeathlyLauncher.", .warning)
            }
        }
    }

    func open(_ url: URL) {
        guard screenshots == nil else { return }
        if !NSWorkspace.shared.open(url) { report("The link could not be opened. Check your default browser and try again.", .warning) }
    }

    func openLogs() {
        guard screenshots == nil else { return }
        do {
            try FileManager.default.createDirectory(at: logger.directory, withIntermediateDirectories: true)
            guard NSWorkspace.shared.open(logger.directory) else { throw CocoaError(.fileReadUnknown) }
        } catch {
            report("The log folder could not be opened.", .warning)
        }
    }

    func report(_ message: String, _ level: LogLevel = .info) {
        if activity.count >= 100 { activity.removeFirst() }
        activity.append(LauncherActivity(level: level, message: message))
    }

    func reportUpdate(_ message: String) {
        switch message {
        case LogMessage.updateCheckFailed.rawValue: record(.updateCheckFailed, .warning)
        case LogMessage.updateDownloadStarted.rawValue: record(.updateDownloadStarted)
        case LogMessage.updateInstallFailed.rawValue: record(.updateInstallFailed, .error)
        case "Ready.": record(.launcherReady)
        default: report(message)
        }
    }

    func record(_ message: LogMessage, _ level: LogLevel = .info) {
        logger.record(message, level: level)
        report(message.rawValue, level)
    }

    #if DEBUG
    func prepareFixture() async throws {
        try await saveAccount(nil, name: "Sample Wizard", username: "wizard-fixture", password: "fixture-only", game: .wizardUS)
        try await saveAccount(nil, name: "Sample Pirate", username: "pirate-fixture", password: "fixture-only", game: .pirateUS)
        setSelected(accounts[1].id, selected: true)
        setSelected(accounts[0].id, selected: true)
        events = try JSONDecoder().decode([GuildEvent].self, from: Data("""
        [
          {"kind":"raid","name":"Weekend Raid","unix_ts":1797613200,"guild":"Deathly Wizards","duration":"2 hours","link":"https://example.com/raid"},
          {"kind":"goldkey","name":"Stone Key Run","unix_ts":1797620400,"guild":"Unknown","duration":"Unknown"}
        ]
        """.utf8))
    }

    func unlockFixture() { goldUnlocked = true }
    #endif
}

private final class FixtureSecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    func read(_ key: String) throws -> Data? { lock.withLock { values[key] } }
    func write(_ value: Data, for key: String) throws { lock.withLock { values[key] = value } }
    func remove(_ key: String) throws { _ = lock.withLock { values.removeValue(forKey: key) } }
}
#endif
