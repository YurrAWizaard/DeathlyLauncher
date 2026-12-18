#if os(macOS) && DEBUG
import AppKit
import SwiftUI

@MainActor
func captureScreenshots(_ model: LauncherModel, at output: URL) async {
    do {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        try await waitForCapture()
        guard let launcher = NSApp.windows.first(where: { $0.isVisible && $0.title == "DeathlyLauncher" })
                ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
            throw CocoaError(.fileReadUnknown)
        }

        func save(_ name: String, _ destination: LauncherSheet? = nil) async throws {
            if model.sheet != nil {
                model.sheet = nil
                try await waitForCapture()
            }
            model.sheet = destination
            try await waitForCapture()
            let window: NSWindow
            if destination != nil {
                guard let sheet = launcher.attachedSheet else { throw CocoaError(.fileReadUnknown) }
                window = sheet
            } else {
                window = launcher
            }
            guard let view = window.contentView else { throw CocoaError(.fileReadUnknown) }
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
        model.launch()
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
        try? FileManager.default.removeItem(at: model.directory)
        NSApp.terminate(nil)
    } catch {
        try? FileManager.default.removeItem(at: model.directory)
        FileHandle.standardError.write(Data("Screenshot capture failed. Run the debug app in a logged-in Mac session and check the output directory.\n".utf8))
        exit(1)
    }
}

private func waitForCapture() async throws {
    try await Task.sleep(for: .milliseconds(450))
}
#endif
