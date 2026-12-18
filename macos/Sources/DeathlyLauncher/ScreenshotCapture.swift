#if os(macOS) && DEBUG
import AppKit
import SwiftUI
import LauncherCore

@MainActor
func captureScreenshots(_ model: LauncherModel, at output: URL) async {
    do {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        await model.start()
        let updater = LauncherUpdater()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 840, height: 620),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false

        func save(
            _ name: String,
            _ destination: LauncherSheet? = nil,
            size: CGSize = CGSize(width: 840, height: 620)
        ) async throws {
            let content: AnyView
            if let destination {
                content = AnyView(LauncherDialogs(model: model, destination: destination))
            } else {
                content = AnyView(LauncherWindow(model: model, updater: updater).frame(width: size.width, height: size.height))
            }
            let view = NSHostingView(rootView: content.environment(\.colorScheme, .dark))
            window.contentView = view
            window.setContentSize(view.fittingSize)
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(300))
            window.displayIfNeeded()
            view.layoutSubtreeIfNeeded()
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                throw CocoaError(.fileReadUnknown)
            }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            guard let image = bitmap.representation(using: .png, properties: [:]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try image.write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
        }

        try await save("01-empty-accounts")
        try await model.prepareFixture()
        try await save("02-accounts")
        model.showsEvents = true
        try await save("03-events")
        model.showsEvents = false
        model.showsActivity = true
        model.report("Sample Wizard is ready for manual sign-in.")
        try await save("04-activity")
        model.showsActivity = false
        guard let account = model.accounts.first else { throw CocoaError(.fileReadUnknown) }
        try await save("05-settings", .settings)
        try await save("06-add-account", .account(nil))
        try await save("07-edit-account", .account(account))
        try await save("08-reveal-password", .password(account))
        try await save("09-remove-account", .remove(account))
        try await save("10-deathly-gold-sign-in", .unlock)
        model.unlockFixture()
        try await save("11-deathly-gold-appearance", .gold)
        try await save("12-auto-login-warning", .autoLogin)
        model.prepareRunningFixture()
        try await save("13-close-game", .closeGame(account))
        try await save("14-close-games", .closeGames)
        model.showsEvents = true
        model.showsActivity = true
        try await save("15-minimum-window", size: CGSize(width: 720, height: 480))
        var scaledSettings = model.settings
        scaledSettings.scale = .percent125
        try model.saveSettings(scaledSettings)
        try await save("16-scaled-window")
        let logo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Assets/DeathlyLogo.png")
        try model.saveTheme(GoldTheme(accentHex: "#86C4BB", backgroundImage: logo, logoImage: logo))
        guard model.backgroundImage != nil, model.logo != nil else { throw CocoaError(.fileReadUnknown) }
        model.showsEvents = false
        model.showsActivity = false
        try await save("17-custom-appearance")
        try await model.saveAccount(account, name: "Edited fixture", username: "edited-fixture",
                                    password: "", game: account.game)
        guard try await model.reveal(account) == "fixture-only" else { throw CocoaError(.fileReadUnknown) }
        try await model.remove(account)
        guard model.accounts.count == 1, !model.selected.contains(account.id) else {
            throw CocoaError(.fileReadUnknown)
        }
        try? FileManager.default.removeItem(at: model.directory)
        exit(0)
    } catch {
        try? FileManager.default.removeItem(at: model.directory)
        FileHandle.standardError.write(Data("Screenshot capture failed. Run the debug app in a logged-in Mac session and check the output directory.\n".utf8))
        exit(1)
    }
}
#endif
