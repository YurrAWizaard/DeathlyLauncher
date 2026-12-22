#if os(macOS) && DEBUG
import AppKit
import SwiftUI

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

        func save(_ name: String, _ destination: LauncherSheet? = nil, width: CGFloat = 840, height: CGFloat = 620) async throws {
            let content: AnyView
            if let destination {
                content = AnyView(LauncherDialogs(model: model, destination: destination))
            } else {
                content = AnyView(LauncherWindow(model: model, updater: updater).frame(width: width, height: height))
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
        model.launch()
        try await save("04-activity")
        model.showsEvents = true
        try await save("13-compact-panels", width: 720, height: 480)
        model.showsEvents = false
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
        exit(0)
    } catch {
        try? FileManager.default.removeItem(at: model.directory)
        FileHandle.standardError.write(Data("Screenshot capture failed. Run the debug app in a logged-in Mac session and check the output directory.\n".utf8))
        exit(1)
    }
}
#endif
