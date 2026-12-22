#if os(macOS)
import AppKit
import LauncherCore
import SwiftUI

@main
@MainActor
enum LauncherEntry {
    static func main() {
        #if DEBUG
        if let output = DeathlyLauncherApp.screenshotDirectory {
            let application = NSApplication.shared
            application.setActivationPolicy(.accessory)
            Task { @MainActor in
                await captureScreenshots(LauncherModel(screenshots: output), at: output)
            }
            application.run()
            exit(1)
        }
        #endif
        DeathlyLauncherApp.main()
    }
}

@MainActor
struct DeathlyLauncherApp: App {
    @StateObject private var model = LauncherModel()
    @StateObject private var updater = LauncherUpdater()

    var body: some Scene {
        Window("DeathlyLauncher", id: "launcher") {
            LauncherWindow(model: model, updater: updater)
                .frame(minWidth: 720, minHeight: 480)
                .preferredColorScheme(.dark)
                .task { await model.start() }
                .task {
                    if model.screenshots == nil { await updater.check() }
                }
                .onChange(of: updater.message) { message in
                    if let message { model.reportUpdate(message) }
                }
        }
        .defaultSize(width: 840, height: 620)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { model.sheet = .settings }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(model.loading || model.sheet != nil)
            }
            CommandGroup(replacing: .newItem) {
                Button("Add account…") { model.sheet = .account(nil) }
                    .keyboardShortcut("n", modifiers: .command)
                    .disabled(model.loading || !model.accountsWritable || model.sheet != nil)
            }
        }
    }

    static var screenshotDirectory: URL? {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--capture-screenshots") else { return nil }
        #if DEBUG
        let path = arguments.dropFirst(flag + 1).first
        if let path, path.hasPrefix("/") { return URL(fileURLWithPath: path, isDirectory: true) }
        FileHandle.standardError.write(Data("Supply an absolute screenshot output directory.\n".utf8))
        #else
        FileHandle.standardError.write(Data("Screenshot capture requires a debug build.\n".utf8))
        #endif
        exit(2)
    }
}

extension Color {
    init(launcherHex: String) {
        let number = UInt32(launcherHex.dropFirst(), radix: 16) ?? 0
        self.init(
            red: Double((number >> 16) & 255) / 255,
            green: Double((number >> 8) & 255) / 255,
            blue: Double(number & 255) / 255
        )
    }
}

enum LauncherColor {
    static let background = Color(launcherHex: "#1B1D1A")
    static let surface = Color(launcherHex: "#242723")
    static let hover = Color(launcherHex: "#2C302A")
    static let line = Color(launcherHex: "#353A33")
    static let strong = Color(launcherHex: "#777F70")
    static let text = Color(launcherHex: "#ECEBDF")
    static let muted = Color(launcherHex: "#9A9C8E")
    static let danger = Color(launcherHex: "#E77B70")
    static let dangerHover = Color(launcherHex: "#F59689")
}

struct LauncherButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, destructive }
    var kind: Kind = .secondary
    var theme = GoldTheme()

    func makeBody(configuration: Configuration) -> some View {
        ButtonFace(configuration: configuration, kind: kind, theme: theme)
    }

    private struct ButtonFace: View {
        let configuration: Configuration
        let kind: Kind
        let theme: GoldTheme
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @State private var hovered = false

        var body: some View {
            let highlight = enabled && (hovered || configuration.isPressed)
            let accent = Color(launcherHex: highlight ? theme.hoverHex : theme.resolvedAccentHex)
            let onAccent = Color(launcherHex: highlight ? theme.onHoverHex : theme.onAccentHex)
            configuration.label
                .fontWeight(kind == .primary ? .semibold : .medium)
                .foregroundStyle(kind == .primary ? onAccent : kind == .destructive ? (highlight ? LauncherColor.dangerHover : LauncherColor.danger) : LauncherColor.text)
                .padding(.horizontal, kind == .ghost ? 8 : 12)
                .padding(.vertical, 7)
                .background {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(kind == .primary ? accent : highlight ? LauncherColor.hover : kind == .ghost ? Color.clear : LauncherColor.surface)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(kind == .secondary || kind == .destructive ? LauncherColor.strong : Color.clear)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    if enabled && focused {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(LauncherColor.text, lineWidth: 2)
                            .padding(-3)
                            .allowsHitTesting(false)
                    }
                }
                .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.48)
                .onHover { hovered = $0 }
        }
    }
}

struct LauncherLogo: View {
    let image: NSImage?
    let size: CGFloat
    let accent: Color

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: size / 2.5))
                    .foregroundStyle(accent)
            }
        }
        .frame(width: size, height: size)
        .background(LauncherColor.background)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(accent, lineWidth: 1.5) }
        .accessibilityHidden(true)
    }
}

private struct MainCheckbox: NSViewRepresentable {
    let title: String
    let state: NSControl.StateValue
    let enabled: Bool
    let help: String
    let action: () -> Void

    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func toggle(_ sender: NSButton) { action() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: context.coordinator, action: #selector(Coordinator.toggle(_:)))
        button.allowsMixedState = true
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.action = action
        button.state = state
        button.isEnabled = enabled
        button.toolTip = help
        button.setAccessibilityLabel(title)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSButton, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }
}

struct LauncherWindow: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var updater: LauncherUpdater

    private var accent: Color { Color(launcherHex: model.effectiveTheme.resolvedAccentHex) }
    private var accentText: Color { Color(launcherHex: model.effectiveTheme.accentTextHex) }
    private var scale: CGFloat { model.settings.scale == .system ? 1 : CGFloat(model.settings.scale.rawValue) / 100 }

    var body: some View {
        GeometryReader { geometry in
            let width = max(640, geometry.size.width / scale)
            let height = max(400, geometry.size.height / scale)
            let layout = VStack(spacing: 0) {
                header
                    .background {
                        if model.backgroundImage != nil {
                            LauncherColor.background.opacity(0.84).padding(.horizontal, -18)
                        }
                    }
                accountsCard
                    .padding(.top, 2)
                    .padding(.bottom, 12)
                    .layoutPriority(1)
                activityCard(height: height)
                    .padding(.bottom, 18)
            }
            .padding(.horizontal, 18)
            .frame(width: width, height: height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: width * scale, height: height * scale, alignment: .topLeading)
            if width * scale > geometry.size.width + 0.5 || height * scale > geometry.size.height + 0.5 {
                ScrollView([.horizontal, .vertical]) { layout }
            } else {
                layout
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(LauncherColor.text)
        .background {
            GeometryReader { size in
                LauncherColor.background
                if let picture = model.backgroundImage {
                    Image(nsImage: picture)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.size.width, height: size.size.height)
                        .clipped()
                        .opacity(GoldTheme.backgroundOpacity)
                        .accessibilityHidden(true)
                }
            }
        }
        .tint(accent)
        .sheet(item: $model.sheet) { destination in
            LauncherDialogs(model: model, destination: destination)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            LauncherLogo(image: model.logo, size: 34, accent: accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("DeathlyLauncher").font(.system(size: 16, weight: .semibold))
                Text("Wizard101 & Pirate101").font(.system(size: 11)).foregroundStyle(LauncherColor.muted)
            }
            Spacer()
            if let version = updater.availableVersion {
                Button { updater.install() } label: { Label("Update to \(version)", systemImage: "arrow.down.circle") }
                    .buttonStyle(LauncherButtonStyle(kind: .primary, theme: model.effectiveTheme))
                    .help("Download and install the signed Mac update.")
                    .disabled(model.isLaunching || model.isClosing)
            }
            Button { model.open(LauncherModel.invite) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "bubble.left.and.bubble.right").foregroundStyle(accent)
                    ViewThatFits(in: .horizontal) {
                        Text("Join our Discord").fixedSize()
                        Text("Discord").fixedSize()
                    }
                }
            }
            .buttonStyle(LauncherButtonStyle())
            .accessibilityLabel("Join our Discord")
            .help("Open the Deathly Wizards Discord invite.")
            Button { model.sheet = .settings } label: { Image(systemName: "gearshape").font(.system(size: 15)) }
                .accessibilityLabel("Settings")
                .help("Settings")
                .buttonStyle(LauncherButtonStyle(kind: .ghost))
                .disabled(model.loading)
        }
        .padding(.leading, 66)
        .frame(height: 60)
    }

    private var accountsCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Accounts").font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                badge(String(model.accounts.count))
                    .accessibilityLabel("\(model.accounts.count) accounts")
                Spacer()
                Button { model.sheet = .account(nil) } label: { Label("Add account", systemImage: "plus") }
                    .buttonStyle(LauncherButtonStyle())
                    .disabled(model.loading || !model.accountsWritable)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            rule
            Group {
                if model.loading {
                    ProgressView("Loading accounts…").controlSize(.small)
                } else if !model.accountsWritable {
                    VStack(spacing: 8) {
                        Text("Accounts could not be loaded").fontWeight(.semibold)
                        Text("Open Logs for details.").foregroundStyle(LauncherColor.muted)
                    }
                } else if model.accounts.isEmpty {
                    ViewThatFits(in: .vertical) {
                        emptyAccounts
                        ScrollView { emptyAccounts }
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(model.accounts) { account in accountRow(account) }
                        }
                        .padding(8)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            rule
            if !model.accounts.isEmpty {
                Text(model.hasLoginHelper
                     ? "Launch submits saved passwords. Automatic sign-in can flag or lock an account. For manual sign-in, open Settings."
                     : "This build opens games for manual sign-in only.")
                    .font(.system(size: 11))
                    .foregroundStyle(LauncherColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
            }
            HStack(spacing: 8) {
                MainCheckbox(
                    title: "Select all",
                    state: model.selected.isEmpty ? .off : model.selected.count == model.selectable.count ? .on : .mixed,
                    enabled: !model.selectable.isEmpty && model.settingsWritable && !model.isLaunching && !model.isClosing,
                    help: "Select every account with an available password"
                ) { model.selectAll() }
                if model.selected.count > 1 {
                    Text("\(model.selected.count) selected")
                        .foregroundStyle(LauncherColor.muted)
                        .monospacedDigit()
                }
                Spacer()
                Button { model.sheet = .closeGames } label: {
                    Label(model.isClosing ? "Closing…" : "Close games", systemImage: "xmark.circle")
                }
                .buttonStyle(LauncherButtonStyle())
                .disabled(!model.hasRunningGames || model.isLaunching || model.isClosing)
                .help(model.hasRunningGames ? "Close verified game sessions." : LauncherModel.closeUnavailable)
                Button(action: model.launch) {
                    Label(launchTitle, systemImage: "play.fill")
                        .frame(minWidth: 112)
                }
                .disabled(model.launchQueue.isEmpty || model.isLaunching || model.isClosing)
                .buttonStyle(LauncherButtonStyle(kind: .primary, theme: model.effectiveTheme))
                .help("Launch the selected accounts in order.")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .launcherCard()
    }

    private var launchTitle: String {
        if model.isLaunching { return "Launching…" }
        return model.hasLoginHelper ? "Launch & Sign In" : "Launch"
    }

    private var emptyAccounts: some View {
        VStack(spacing: 7) {
            LauncherLogo(image: model.logo, size: 120, accent: accent).opacity(0.25)
            Text("No accounts yet").font(.system(size: 15, weight: .semibold)).padding(.top, 9)
            Text("Add a Wizard101 or Pirate101 account to get started.").foregroundStyle(LauncherColor.muted)
            Button("Add account") { model.sheet = .account(nil) }
                .buttonStyle(LauncherButtonStyle(kind: .primary, theme: model.effectiveTheme))
                .padding(.top, 9)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }

    private func accountRow(_ account: Account) -> some View {
        let position = model.selected.firstIndex(of: account.id)
        let status = model.passwordStatus[account.id]
        return HStack(spacing: 10) {
            Toggle(isOn: Binding(
                get: { position != nil },
                set: { model.setSelected(account.id, selected: $0) }
            )) { Text("Select \(account.displayName)") }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(status != .available || !model.settingsWritable || model.isLaunching || model.isClosing)
            HStack(spacing: 10) {
                Group {
                    if let position {
                        Text("\(position + 1)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(launcherHex: model.effectiveTheme.onAccentHex))
                            .frame(minWidth: 21, minHeight: 21)
                            .background(accent, in: Circle())
                            .help("Launch order \(position + 1)")
                            .accessibilityLabel("Launch order \(position + 1)")
                    } else {
                        Color.clear.accessibilityHidden(true)
                    }
                }
                .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(account.displayName).fontWeight(.semibold)
                    Text(account.username).font(.system(size: 11)).foregroundStyle(LauncherColor.muted)
                }
                .lineLimit(1)
                .help("\(account.displayName)\n\(account.username)")
                Spacer()
                badge(account.game.game)
                badge(account.game.region)
                if model.isRunning(account.id) {
                    badge("Running")
                } else if account.autoLoginRefused {
                    badge("Manual sign-in").help("Automatic sign-in stopped after an unconfirmed or refused attempt. Save the password again with Edit to retry.")
                }
                if let status, status != .available {
                    badge(status == .missing ? "Password missing" : "Password unavailable")
                        .foregroundStyle(LauncherColor.danger)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard status == .available, model.settingsWritable, !model.isLaunching, !model.isClosing else { return }
                model.setSelected(account.id, selected: position == nil)
            }
            Menu {
                accountActions(account)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 24)
                    .accessibilityLabel("Actions for \(account.displayName)")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Actions for \(account.displayName)")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(position != nil ? accent.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .contextMenu { accountActions(account) }
    }

    @ViewBuilder
    private func accountActions(_ account: Account) -> some View {
        Button("Edit account") { model.sheet = .account(account) }
            .disabled(model.isRunning(account.id) || model.isLaunching || model.isClosing)
        Button("Reveal password") { model.sheet = .password(account) }
        Button("Close game") { model.sheet = .closeGame(account) }
            .disabled(!model.isRunning(account.id) || model.isLaunching || model.isClosing)
        Divider()
        Button("Remove account", role: .destructive) { model.sheet = .remove(account) }
            .disabled(model.isRunning(account.id) || model.isLaunching || model.isClosing)
    }

    private func activityCard(height: CGFloat) -> some View {
        let both = model.showsEvents && model.showsActivity
        // Reserve space for the account controls and a full row at larger app scales.
        let panelBudget = (height - 310) / (both ? 2 : 1)
        let eventHeight = min(panelBudget, both ? 170 : 220, height * (both ? 0.20 : 0.32))
        let activityHeight = min(panelBudget, 140, height * (both ? 0.18 : 0.30))
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(accent).frame(width: 7, height: 7).accessibilityHidden(true)
                Text(model.activity.last?.message ?? "Ready")
                    .foregroundStyle(LauncherColor.muted)
                    .lineLimit(1)
                    .help(model.activity.last?.message ?? "Ready")
                Spacer()
                panelToggle("Events", icon: "calendar", expanded: $model.showsEvents)
                    .help("This week’s and next week’s raids and gold keys.")
                Button(action: model.openLogs) { Label("Logs", systemImage: "folder") }
                    .buttonStyle(LauncherButtonStyle(kind: .ghost))
                    .help("Open the log folder in Finder.")
                panelToggle("Activity", icon: nil, expanded: $model.showsActivity)
            }
            .font(.system(size: 12))
            .padding(.leading, 14)
            .padding(.trailing, 5)
            .padding(.vertical, 4)
            if model.showsEvents {
                rule
                eventsPanel.frame(height: eventHeight)
            }
            if model.showsActivity {
                rule
                activityPanel.frame(height: activityHeight)
            }
        }
        .launcherCard()
    }

    private func panelToggle(_ title: String, icon: String?, expanded: Binding<Bool>) -> some View {
        Button { expanded.wrappedValue.toggle() } label: {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
                Image(systemName: expanded.wrappedValue ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
        }
        .buttonStyle(LauncherButtonStyle(kind: .ghost))
        .accessibilityLabel(title)
        .accessibilityValue(expanded.wrappedValue ? "Expanded" : "Collapsed")
    }

    private var eventsPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if model.eventsLoading {
                    ProgressView("Checking guild events…").controlSize(.small)
                } else if model.events.allSatisfy({ $0.kind != "raid" && $0.kind != "goldkey" }) {
                    Text("No events posted yet.").foregroundStyle(LauncherColor.muted)
                } else {
                    eventGroup("Raids", kind: "raid")
                    eventGroup("Gold Keys", kind: "goldkey")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
        }
    }

    @ViewBuilder
    private func eventGroup(_ title: String, kind: String) -> some View {
        let events = model.events.filter { $0.kind == kind }
        if !events.isEmpty {
            Text(title).fontWeight(.semibold).foregroundStyle(accentText).accessibilityAddTraits(.isHeader)
            ForEach(events.indices, id: \.self) { index in
                let event = events[index]
                if let url = event.link {
                    Button { model.open(url) } label: { eventRow(event, linked: true) }
                        .buttonStyle(LauncherButtonStyle(kind: .ghost))
                        .help("Open event sign-up.")
                } else {
                    eventRow(event, linked: false).padding(.horizontal, 8).padding(.vertical, 7)
                }
            }
        }
    }

    private func eventRow(_ event: GuildEvent, linked: Bool) -> some View {
        HStack(spacing: 10) {
            Text(event.formattedDate())
                .monospacedDigit()
                .frame(minWidth: 166, alignment: .leading)
            Text(event.name)
                .fontWeight(.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
            let detail = [event.guild, event.duration].compactMap { $0 }.joined(separator: " · ")
            if !detail.isEmpty { Text(detail).foregroundStyle(LauncherColor.muted) }
            if linked { Image(systemName: "arrow.up.right").font(.system(size: 9)).accessibilityHidden(true) }
        }
        .font(.system(size: 12))
    }

    private var activityPanel: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(model.activity) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Text(entry.date, style: .time).foregroundStyle(LauncherColor.muted)
                            Text(entry.level.rawValue)
                                .foregroundStyle(entry.level == .warning ? accentText : entry.level == .error ? LauncherColor.danger : LauncherColor.muted)
                            Text(entry.message)
                        }
                    }
                    Color.clear.frame(height: 1).id("activity-end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .padding(12)
            }
            .onAppear { proxy.scrollTo("activity-end", anchor: .bottom) }
            .onChange(of: model.activity.last?.id) { _ in proxy.scrollTo("activity-end", anchor: .bottom) }
        }
    }

    private var rule: some View { LauncherColor.line.frame(height: 1) }

    private func badge(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(LauncherColor.hover, in: Capsule())
            .overlay { Capsule().strokeBorder(LauncherColor.line) }
    }
}

private extension View {
    func launcherCard() -> some View {
        background(LauncherColor.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(LauncherColor.line).allowsHitTesting(false) }
    }

}
#endif
