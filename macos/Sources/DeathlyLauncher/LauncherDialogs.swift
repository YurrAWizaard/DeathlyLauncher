#if os(macOS)
import AppKit
import LauncherCore
import SwiftUI
import UniformTypeIdentifiers

struct LauncherDialogs: View {
    @ObservedObject var model: LauncherModel
    let destination: LauncherSheet

    var body: some View {
        Group {
            switch destination {
            case .settings: LauncherSettingsDialog(model: model)
            case .account(let old): AccountEditor(model: model, old: old)
            case .password(let account): PasswordDialog(model: model, account: account)
            case .remove(let account): RemoveDialog(model: model, account: account)
            case .closeGame(let account): CloseGamesDialog(model: model, account: account)
            case .closeGames: CloseGamesDialog(model: model, account: nil)
            case .unlock: GoldUnlockDialog(model: model)
            case .gold: GoldAppearanceDialog(model: model)
            case .autoLogin:
                AutoLoginDialog(model: model, cancel: { model.sheet = nil }, accept: { model.sheet = nil })
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(LauncherColor.text)
        .tint(Color(launcherHex: model.effectiveTheme.resolvedAccentHex))
        .background(LauncherColor.background)
    }
}

private struct DialogFrame<Content: View>: View {
    @ObservedObject var model: LauncherModel
    let title: String
    var width: CGFloat = 440
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                LauncherLogo(image: model.logo, size: 26, accent: Color(launcherHex: model.effectiveTheme.resolvedAccentHex))
                Text(title).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding(20)
        .frame(width: width, alignment: .leading)
    }
}

private struct DialogActions: View {
    @ObservedObject var model: LauncherModel
    let title: String
    var cancelTitle = "Cancel"
    var disabled = false
    var busy = false
    var cancel: (() -> Void)?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Spacer()
            if busy { ProgressView().controlSize(.small) }
            Button(cancelTitle) {
                if let cancel { cancel() } else { model.sheet = nil }
            }
            .buttonStyle(LauncherButtonStyle())
            .keyboardShortcut(.cancelAction)
            .disabled(busy && cancel == nil)
            Button(title, action: action)
                .buttonStyle(LauncherButtonStyle(kind: .primary, theme: model.effectiveTheme))
                .keyboardShortcut(.defaultAction)
                .disabled(disabled || busy)
        }
    }
}

private struct DialogError: View {
    let message: String?

    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundStyle(LauncherColor.danger)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct LauncherSettingsDialog: View {
    @ObservedObject var model: LauncherModel
    @State private var draft = LauncherSettings()
    @State private var paths: [GameVersion: String] = [:]
    @State private var statuses: [GameVersion: InstallStatus] = [:]
    @State private var error: String?
    @State private var confirmsRisk = false

    private var version: String {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return "Development build"
        }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return build.map { "Version \(version) (\($0))" } ?? "Version \(version)"
    }

    var body: some View {
        DialogFrame(model: model, title: "Settings", width: 560) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Appearance").fontWeight(.semibold)
                        Picker("App scale", selection: $draft.scale) {
                            ForEach(AppScale.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Button {
                            model.sheet = model.goldUnlocked ? .gold : .unlock
                        } label: {
                            Label(model.goldUnlocked ? "Deathly Gold appearance" : "Unlock Deathly Gold", systemImage: "sparkles")
                        }
                        .buttonStyle(LauncherButtonStyle())
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Game installs").fontWeight(.semibold)
                        installRow(.wizardUS)
                        installRow(.wizardEU)
                        installRow(.pirateUS)
                        Text("Save changes to application paths before opening a game.")
                            .font(.system(size: 11))
                            .foregroundStyle(LauncherColor.muted)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Enable automated login", isOn: Binding(
                            get: { draft.autoLoginEnabled },
                            set: { enabled in
                                if enabled && !draft.autoLoginRiskAcknowledged {
                                    confirmsRisk = true
                                } else {
                                    try? draft.setAutoLoginEnabled(enabled)
                                }
                            }
                        ))
                        .toggleStyle(.checkbox)
                        .disabled(!WizardLogin.available && model.screenshots == nil && !draft.autoLoginEnabled)
                        Text(WizardLogin.available || model.screenshots != nil
                             ? "Experimental. Select one Wizard101 US account. Keep the official launcher in front."
                             : "This build does not include the Wizard101 sign-in helper.")
                            .foregroundStyle(LauncherColor.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(version).font(.system(size: 11)).foregroundStyle(LauncherColor.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(idealHeight: 460, maxHeight: 460)
            DialogError(message: error)
            DialogActions(model: model, title: "Save", disabled: !model.settingsWritable, action: save)
        }
        .onAppear {
            draft = model.settings
            paths = draft.installLocations.mapValues(\.path)
            if !model.settingsWritable { error = "Saved settings could not be read. Open Logs for details." }
        }
        .task {
            let initial = model.settings.installLocations
            if model.screenshots != nil {
                statuses = [.wizardUS: .candidate(URL(fileURLWithPath: "/Applications/Wizard101.app")),
                            .wizardEU: .unsupported,
                            .pirateUS: .candidate(URL(fileURLWithPath: "/Applications/Pirate101.app"))]
                return
            }
            statuses = await Task.detached {
                let discovery = InstallDiscovery()
                return Dictionary(uniqueKeysWithValues: GameVersion.allCases.map {
                    ($0, discovery.status(for: $0, saved: initial[$0]))
                })
            }.value
        }
        .sheet(isPresented: $confirmsRisk) {
            AutoLoginDialog(
                model: model,
                cancel: { confirmsRisk = false },
                accept: {
                    try? draft.setAutoLoginEnabled(true, consent: .acceptedAccountRisk)
                    confirmsRisk = false
                }
            )
        }
    }

    private func installRow(_ version: GameVersion) -> some View {
        let status = statuses[version]
        let field = Binding(get: { paths[version] ?? "" }, set: { paths[version] = $0 })
        return VStack(alignment: .leading, spacing: 4) {
            Text(version == .wizardUS ? "Wizard101 US Regular" : version.label)
                .font(.system(size: 12, weight: .medium))
            if version.hasOfficialMacClient {
                HStack(spacing: 8) {
                    TextField("Application path", text: field, prompt: Text(candidatePath(status) ?? "No application selected"))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("\(version.label) application path")
                    if field.wrappedValue.isEmpty, let found = candidatePath(status) {
                        Button("Use found app") { paths[version] = found }
                            .buttonStyle(LauncherButtonStyle())
                    }
                    Button("Browse…") {
                        if model.screenshots == nil, let url = chooseFile(.applicationBundle) { paths[version] = url.path }
                    }
                    .buttonStyle(LauncherButtonStyle())
                    .accessibilityLabel("Browse for \(version.label)")
                }
            }
            HStack(spacing: 8) {
                Text(installDescription(status))
                    .font(.system(size: 11))
                    .foregroundStyle(LauncherColor.muted)
                if version.hasOfficialMacClient {
                    Spacer()
                    Button("Open for manual sign-in") {
                        model.sheet = nil
                        model.launchManually(version)
                    }
                    .buttonStyle(LauncherButtonStyle())
                    .accessibilityLabel("Open \(version.label) for manual sign-in")
                    .disabled(
                        candidatePath(status) == nil || model.isLaunching || model.isClosing
                            || field.wrappedValue != (model.settings.installLocations[version]?.path ?? "")
                    )
                }
            }
        }
    }

    private func candidatePath(_ status: InstallStatus?) -> String? {
        if case .candidate(let url) = status { return url.path }
        return nil
    }

    private func installDescription(_ status: InstallStatus?) -> String {
        switch status {
        case .unsupported: "A Mac client is unavailable for this region."
        case .candidate: "Found. Publisher checked on launch."
        case .choose: "Multiple applications found. Browse to select one."
        case .savedLocationUnavailable: "The saved application could not be found. Browse to locate it."
        case .invalidSelection: "The saved selection could not be verified. Browse for the official application."
        case .notFound: "Application not found. You can set the location later."
        case nil: "Checking for installed applications…"
        }
    }

    private func save() {
        var next = draft
        let discovery = InstallDiscovery()
        for version in GameVersion.allCases where version.hasOfficialMacClient {
            let path = (paths[version] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty else {
                next.installLocations.removeValue(forKey: version)
                continue
            }
            if path == model.settings.installLocations[version]?.path { continue }
            guard path.hasPrefix("/"),
                  case .candidate(let url) = discovery.validate(URL(fileURLWithPath: path), for: version) else {
                model.record(.installRejected, .warning)
                error = "Choose the \(version.label) Mac application using Browse."
                return
            }
            next.installLocations[version] = url
        }
        do {
            try model.saveSettings(next)
            if next.installLocations != draft.installLocations { model.record(.installSelected) }
            model.sheet = nil
        } catch {
            model.record(.settingsSaveFailed, .error)
            self.error = "Settings could not be saved. Check the application data folder and try again."
        }
    }
}

private struct AccountEditor: View {
    @ObservedObject var model: LauncherModel
    let old: Account?
    @State private var name = ""
    @State private var username = ""
    @State private var password = ""
    @State private var game: GameVersion = .wizardUS
    @State private var busy = false
    @State private var error: String?
    @FocusState private var nameFocused: Bool

    var body: some View {
        DialogFrame(model: model, title: old == nil ? "Add account" : "Edit account") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Display name")
                    TextField("Display name", text: $name).labelsHidden().focused($nameFocused)
                }
                GridRow {
                    Text("Username")
                    TextField("Username", text: $username).labelsHidden()
                }
                GridRow {
                    Text("Password")
                    SecureField("Password", text: $password).labelsHidden()
                        .disabled(!model.supportsPasswordStorage)
                }
                if old != nil {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        Text("Leave the password blank to keep the saved password.")
                            .font(.system(size: 11))
                            .foregroundStyle(LauncherColor.muted)
                    }
                }
                GridRow {
                    Text("Game")
                    Picker("Game", selection: Binding(
                        get: { game.game },
                        set: { game = $0 == "Pirate101" ? .pirateUS : .wizardUS }
                    )) {
                        Text("Wizard101").tag("Wizard101")
                        Text("Pirate101").tag("Pirate101")
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("Server")
                    Picker("Server", selection: $game) {
                        if game == .pirateUS {
                            Text("US").tag(GameVersion.pirateUS)
                        } else {
                            Text("US").tag(GameVersion.wizardUS)
                            Text("EU").tag(GameVersion.wizardEU)
                        }
                    }
                    .labelsHidden()
                    .disabled(game == .pirateUS)
                }
                GridRow {
                    Text("Client")
                    Picker("Client", selection: .constant("Regular")) {
                        Text("Regular").tag("Regular")
                    }
                    .labelsHidden()
                    .disabled(true)
                }
            }
            .textFieldStyle(.roundedBorder)
            .disabled(busy)
            if !model.supportsPasswordStorage {
                DialogError(message: "This local build needs a Secure Enclave to save passwords. Open a game from Settings to sign in manually.")
            }
            if game == .wizardEU {
                Text("A Mac client is unavailable for Wizard101 EU. You can still save this account.")
                    .font(.system(size: 11))
                    .foregroundStyle(LauncherColor.muted)
            }
            DialogError(message: error)
            DialogActions(model: model, title: old == nil ? "Save account" : "Save changes", disabled: old == nil && !model.supportsPasswordStorage, busy: busy, action: save)
        }
        .interactiveDismissDisabled(busy)
        .onAppear {
            name = old?.displayName ?? ""
            username = old?.username ?? ""
            game = old?.game ?? .wizardUS
            nameFocused = true
        }
        .onDisappear { password = "" }
    }

    private func save() {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await model.saveAccount(old, name: name, username: username, password: password, game: game)
                model.sheet = nil
            } catch {
                switch error as? AccountStoreError {
                case .missingDisplayName, .missingUsername: self.error = "Fill in the display name and username."
                case .missingPassword: self.error = "Enter a password for this account."
                case .duplicateDisplayName: self.error = "An account already uses that display name."
                case .secretWriteFailed, .secretReadFailed: self.error = "Could not access the password. Unlock this Mac and its login Keychain. Local builds require a Secure Enclave. You can also start a game from Settings."
                default: self.error = "The account could not be saved. Open Logs for details."
                }
            }
        }
    }
}

private struct PasswordDialog: View {
    @ObservedObject var model: LauncherModel
    let account: Account
    @State private var visiblePassword: String?
    @State private var copied = false
    @State private var error: String?
    @State private var pending: Task<Void, Never>?

    var body: some View {
        DialogFrame(model: model, title: "Reveal password") {
            VStack(alignment: .leading, spacing: 6) {
                Text(account.displayName).fontWeight(.semibold)
                Text(visiblePassword ?? "••••••••")
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .padding(.horizontal, 9)
                    .background(LauncherColor.surface, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel(visiblePassword == nil ? "Password hidden" : "Password visible")
                Text(visiblePassword == nil
                     ? "Hidden. Press Show to read the password, or Copy to use it elsewhere. You can also type it into the game."
                     : "On screen now. Close this window when you are done.")
                    .foregroundStyle(LauncherColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DialogError(message: error)
            HStack(spacing: 8) {
                Button(visiblePassword == nil ? "Show" : "Hide") {
                    if visiblePassword != nil { visiblePassword = nil } else { request(copy: false) }
                }
                .disabled(pending != nil)
                .buttonStyle(LauncherButtonStyle())
                Button(copied ? "Copied" : "Copy") { request(copy: true) }
                    .disabled(pending != nil)
                    .buttonStyle(LauncherButtonStyle())
                Spacer()
                Button("Close") { model.sheet = nil }
                    .buttonStyle(LauncherButtonStyle(kind: .primary, theme: model.effectiveTheme))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .onDisappear {
            pending?.cancel()
            visiblePassword = nil
        }
    }

    private func request(copy: Bool) {
        pending = Task {
            defer { pending = nil }
            error = nil
            do {
                let password = try await model.reveal(account)
                try Task.checkCancellation()
                if copy {
                    if model.screenshots != nil {
                        copied = true
                        return
                    }
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    if pasteboard.setString(password, forType: .string) { copied = true }
                    else { error = "The password could not be copied. Press Show to read it." }
                } else {
                    visiblePassword = password
                }
            } catch is CancellationError {
                return
            } catch {
                self.error = "The saved password is unavailable. Edit the account to enter it again."
            }
        }
    }
}

private struct RemoveDialog: View {
    @ObservedObject var model: LauncherModel
    let account: Account
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        DialogFrame(model: model, title: "Remove account?") {
            Text("Remove “\(account.displayName)” and its Keychain password from this Mac?")
                .fixedSize(horizontal: false, vertical: true)
            DialogError(message: error)
            HStack(spacing: 8) {
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Cancel") { model.sheet = nil }
                    .buttonStyle(LauncherButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Remove", role: .destructive) {
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            try await model.remove(account)
                            model.sheet = nil
                        } catch {
                            self.error = "The account could not be removed. Check Keychain and try again."
                        }
                    }
                }
                .buttonStyle(LauncherButtonStyle(kind: .destructive))
            }
            .disabled(busy)
        }
        .interactiveDismissDisabled(busy)
    }
}

private struct CloseGamesDialog: View {
    @ObservedObject var model: LauncherModel
    let account: Account?

    private var title: String { account == nil ? "Close games" : "Close game" }

    private var prompt: String {
        if let account { return "Close the game for “\(account.displayName)”?" }
        let names = model.accounts.filter { model.isRunning($0.id) }.map(\.displayName)
        if names.isEmpty { return "Close the games opened from Settings?" }
        return "Close the games for \(names.formatted(.list(type: .and))) and any games opened from Settings?"
    }

    var body: some View {
        DialogFrame(model: model, title: title + "?") {
            VStack(alignment: .leading, spacing: 8) {
                Text(prompt)
                Text("A character in a battle leaves it. Games that fail to close may be forced to quit.")
                    .foregroundStyle(LauncherColor.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { model.sheet = nil }
                    .buttonStyle(LauncherButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(title, role: .destructive) {
                    model.sheet = nil
                    if let account {
                        model.closeGame(account.id)
                    } else {
                        model.closeGames()
                    }
                }
                .buttonStyle(LauncherButtonStyle(kind: .destructive))
            }
        }
    }
}

private struct GoldUnlockDialog: View {
    @ObservedObject var model: LauncherModel
    @State private var signIn: Task<Void, Never>?
    @State private var error: String?

    var body: some View {
        DialogFrame(model: model, title: "Unlock Deathly Gold") {
            Text("Deathly Wizards Discord members can customize the launcher’s accent colour, background and logo.")
            Text("Sign in with Discord in your browser to verify your server membership.")
                .foregroundStyle(LauncherColor.muted)
            if signIn != nil {
                Text("Waiting for you to approve in your browser…")
                    .foregroundStyle(LauncherColor.muted)
            }
            DialogError(message: error)
            HStack(spacing: 8) {
                Button("Join our Discord") { model.open(LauncherModel.invite) }
                    .buttonStyle(LauncherButtonStyle())
                Spacer()
                Button("Cancel") {
                    signIn?.cancel()
                    model.sheet = nil
                }
                .buttonStyle(LauncherButtonStyle())
                .keyboardShortcut(.cancelAction)
                Button("Sign in with Discord") {
                    error = nil
                    signIn = Task {
                        defer { signIn = nil }
                        let result = await model.signIn()
                        if Task.isCancelled { return }
                        if let result { error = result } else { model.sheet = .gold }
                    }
                }
                .buttonStyle(LauncherButtonStyle(kind: .primary, theme: model.effectiveTheme))
                .keyboardShortcut(.defaultAction)
                .disabled(signIn != nil)
            }
        }
        .onDisappear { signIn?.cancel() }
    }
}

private struct GoldAppearanceDialog: View {
    @ObservedObject var model: LauncherModel
    @State private var draft = GoldTheme()
    @State private var error: String?

    var body: some View {
        DialogFrame(model: model, title: "Deathly Gold", width: 500) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Accent colour").fontWeight(.semibold)
                HStack(spacing: 8) {
                    TextField("Hex colour", text: $draft.accentHex)
                        .font(.system(.body, design: .monospaced))
                        .help("Enter a hex colour such as #C9A04F.")
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(launcherHex: draft.resolvedAccentHex))
                        .frame(width: 36, height: 23)
                        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(LauncherColor.strong) }
                        .accessibilityLabel("Accent preview \(draft.resolvedAccentHex)")
                    Button("Reset") { draft.accentHex = GoldTheme.defaultAccentHex }
                        .buttonStyle(LauncherButtonStyle())
                }
                if GoldTheme.normalizedAccentHex(draft.accentHex) == nil {
                    Text("Enter a hex colour such as #C9A04F. Gold is used for invalid colours.")
                        .font(.system(size: 11))
                        .foregroundStyle(LauncherColor.muted)
                }
            }
            imagePicker("Background image", reset: "Clear", field: $draft.backgroundImage)
            imagePicker("Launcher logo", reset: "Reset", field: $draft.logoImage)
            DialogError(message: error)
            DialogActions(model: model, title: "Save") {
                do {
                    try model.saveTheme(draft)
                    model.sheet = nil
                } catch {
                    self.error = "The appearance could not be saved. Check the selected images and try again."
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .onAppear { draft = model.theme }
    }

    private func imagePicker(_ title: String, reset: String, field: Binding<URL?>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).fontWeight(.semibold)
            HStack(spacing: 8) {
                Text(field.wrappedValue?.path ?? "Default")
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(LauncherColor.muted)
                Button("Browse…") {
                    guard model.screenshots == nil, let url = chooseFile(.image) else { return }
                    guard NSImage(contentsOf: url)?.isValid == true else {
                        error = "Choose a readable image file."
                        return
                    }
                    error = nil
                    field.wrappedValue = url
                }
                .buttonStyle(LauncherButtonStyle())
                .accessibilityLabel("Browse for \(title.lowercased())")
                Button(reset) { field.wrappedValue = nil }
                    .buttonStyle(LauncherButtonStyle())
                    .accessibilityLabel("\(reset) \(title.lowercased())")
            }
        }
    }
}

private struct AutoLoginDialog: View {
    @ObservedObject var model: LauncherModel
    let cancel: () -> Void
    let accept: () -> Void

    var body: some View {
        DialogFrame(model: model, title: "Enable automated login?") {
            Text(AutoLoginConsent.riskNotice)
            Text("For one selected Wizard101 US account, Launch will enter your saved credentials and submit once in the official launcher. A refusal or unconfirmed result pauses automatic sign-in for that account.")
            DialogActions(model: model, title: "Enable automated login", cancelTitle: "Use manual sign-in", cancel: cancel, action: accept)
        }
        .font(.system(size: 13))
        .foregroundStyle(LauncherColor.text)
        .background(LauncherColor.background)
    }
}

@MainActor
private func chooseFile(_ type: UTType) -> URL? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [type]
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = false
    return panel.runModal() == .OK ? panel.url : nil
}
#endif
