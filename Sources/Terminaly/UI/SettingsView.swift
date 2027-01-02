import SwiftUI
import TerminalyKit

struct SettingsView: View {
    @State private var tab = ProcessInfo.processInfo.environment["TERMINALY_SETTINGS_TAB"] ?? "presets"

    var body: some View {
        TabView(selection: $tab) {
            PresetsSettings().tabItem { Label("Presets", systemImage: "list.bullet") }.tag("presets")
            IntegrationsSettings().tabItem { Label("Agents", systemImage: "sparkles") }.tag("agents")
            TerminalSettings().tabItem { Label("Terminal", systemImage: "terminal") }.tag("terminal")
            WebSettings().tabItem { Label("Web", systemImage: "globe") }.tag("web")
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
        }
        .frame(width: 600, height: 520)
    }
}

private struct PresetsSettings: View {
    @Environment(AppStore.self) private var store
    @State private var selection: UUID?

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading) {
            Table($store.presets, selection: $selection) {
                TableColumn("Label") { $p in TextField("", text: $p.label) }
                    .width(110)
                TableColumn("Command") { $p in
                    TextField("(login shell)", text: $p.command).font(.system(.body, design: .monospaced))
                }
                TableColumn("Symbol") { $p in TextField("", text: $p.symbol) }
                    .width(110)
            }
            HStack {
                Button { store.presets.append(Preset(label: "New", command: "")) } label: { Image(systemName: "plus") }
                Button {
                    store.presets.removeAll { $0.id == selection }
                } label: { Image(systemName: "minus") }
                    .disabled(selection == nil || store.presets.count <= 1)
                Spacer()
                Text("First preset is the ⌘T default. Commands run in your login shell.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .onChange(of: store.presets) { _, _ in store.scheduleSave() }
    }
}

private struct IntegrationsSettings: View {
    @State private var installed = ClaudeHookInstaller.isInstalled
    @State private var error: String?
    @State private var codex = CodexHookInstaller.isInstalled()
    @State private var codexError: String?
    @State private var openCode = OpenCodePluginInstaller.state()
    @State private var openCodeError: String?
    @State private var skill = SkillInstaller.swarm.state()
    @State private var scheduleSkill = SkillInstaller.schedule.state()
    @State private var scheduleSkillError: String?
    @State private var skillError: String?
    @State private var maxWorkers = DaemonConfig.load().maxWorkers ?? DaemonConfig.defaultMaxWorkers
    @State private var mcpServers: [ClaudeMCP.Server] = []
    @State private var mcpError: String?

    var body: some View {
        Form {
            Section("Claude Code") {
                LabeledContent("Status hooks") {
                    Text(installed ? LocalizedStringKey("Installed") : LocalizedStringKey("Not installed"))
                        .foregroundStyle(installed ? .green : .secondary)
                }
                Text("Adds hooks to ~/.claude/settings.json so sessions report Working / Ready / Needs input and trigger notifications. Hooks do nothing outside Terminaly. A backup is saved as settings.json.terminaly-backup.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(installed ? LocalizedStringKey("Reinstall Hooks") : LocalizedStringKey("Install Hooks")) {
                        run(ClaudeHookInstaller.install)
                    }
                    if installed {
                        Button("Remove Hooks") { run(ClaudeHookInstaller.uninstall) }
                    }
                }
                if let error { Text(error).foregroundStyle(.red).font(.caption) }
            }
            Section("MCP servers") {
                if mcpServers.isEmpty {
                    Text("No MCP servers set up for every project.").foregroundStyle(.secondary)
                }
                ForEach(mcpServers) { server in
                    Toggle(isOn: Binding(get: { server.enabled }, set: { setMCPDefault(server, on: $0) })) {
                        Text(verbatim: server.label)
                        if case .plugin(let plugin) = server.source {
                            Text("Plugin \(plugin)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Each server is a separate process in every Claude Code session, often 100–300 MB. One switched off here stays installed but starts off in every project; turn it on for a project from the session's “…” menu.")
                    .font(.caption).foregroundStyle(.secondary)
                if let mcpError { Text(mcpError).foregroundStyle(.red).font(.caption) }
            }
            .task { mcpServers = await Task.detached { ClaudeMCP.globalServers() }.value }
            Section("Codex") {
                LabeledContent("Status hooks") {
                    Text(codex ? LocalizedStringKey("Installed") : LocalizedStringKey("Not installed"))
                        .foregroundStyle(codex ? .green : .secondary)
                }
                Text("Adds hooks to ~/.codex/hooks.json so Codex sessions report Working / Ready / Needs input, trigger notifications and can be resumed. Hooks do nothing outside Terminaly. A backup is saved as hooks.json.terminaly-backup. Codex ignores new hooks until you trust them: type /hooks in a Codex session once after installing.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(codex ? LocalizedStringKey("Reinstall Hooks") : LocalizedStringKey("Install Hooks")) {
                        runCodex { try CodexHookInstaller.install() }
                    }
                    if codex {
                        Button("Remove Hooks") { runCodex { try CodexHookInstaller.uninstall() } }
                    }
                }
                if let codexError { Text(codexError).foregroundStyle(.red).font(.caption) }
            }
            Section("OpenCode") {
                LabeledContent("Status plugin") {
                    switch openCode {
                    case .current: Text("Up to date").foregroundStyle(.green)
                    case .outdated: Text("Update available").foregroundStyle(SessionStatus.needsInput.text)
                    case .missing: Text("Not set up").foregroundStyle(.secondary)
                    }
                }
                Text("Adds a plugin to ~/.config/opencode/plugins so opencode sessions report Working / Ready / Needs input, trigger notifications and can be resumed. It does nothing outside Terminaly. Needs opencode 2; restart running opencode sessions after installing.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if openCode != .current {
                        Button(openCode == .outdated ? LocalizedStringKey("Update Plugin") : LocalizedStringKey("Install Plugin")) {
                            runOpenCode { try OpenCodePluginInstaller.install() }
                        }
                    }
                    if openCode != .missing {
                        Button("Remove Plugin") { runOpenCode { try OpenCodePluginInstaller.uninstall() } }
                    }
                }
                if let openCodeError { Text(openCodeError).foregroundStyle(.red).font(.caption) }
            }
            Section("Swarm") {
                LabeledContent("Swarm skill") {
                    switch skill {
                    case .current: Text("Up to date").foregroundStyle(.green)
                    case .outdated: Text("Update available").foregroundStyle(SessionStatus.needsInput.text)
                    case .missing: Text("Not set up").foregroundStyle(.secondary)
                    }
                }
                Text("Teaches Claude Code and opencode to split a big task among worker sessions, each in its own git worktree, and to review and merge their work. Ask the agent for a swarm. Installed in ~/.claude/skills, which opencode reads too.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if skill != .current {
                        Button(skill == .outdated ? LocalizedStringKey("Update Skill") : LocalizedStringKey("Install Skill")) {
                            runSkill { try SkillInstaller.swarm.install() }
                        }
                    }
                    if skill != .missing {
                        Button("Remove Skill") { runSkill { try SkillInstaller.swarm.uninstall() } }
                    }
                }
                if let skillError { Text(skillError).foregroundStyle(.red).font(.caption) }
                Stepper("Workers per session: \(maxWorkers)", value: $maxWorkers, in: DaemonConfig.maxWorkersRange)
                    .onChange(of: maxWorkers) { _, n in
                        var config = DaemonConfig.load()
                        config.maxWorkers = n
                        do {
                            try config.save()
                            skillError = nil
                        } catch {
                            skillError = error.localizedDescription
                        }
                    }
                Text("How many workers one session may have running at once. A worker cannot start workers of its own.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Scheduled tasks") {
                LabeledContent("Scheduling skill") {
                    switch scheduleSkill {
                    case .current: Text("Up to date").foregroundStyle(.green)
                    case .outdated: Text("Update available").foregroundStyle(SessionStatus.needsInput.text)
                    case .missing: Text("Not set up").foregroundStyle(.secondary)
                    }
                }
                Text("Teaches Claude Code and opencode to schedule work: ask the agent to do something at a given time or every so often and it creates a task in the project. See them in the project's menu → Scheduled Tasks…, where each one can be turned off. Installed in ~/.claude/skills.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if scheduleSkill != .current {
                        Button(scheduleSkill == .outdated ? LocalizedStringKey("Update Skill") : LocalizedStringKey("Install Skill")) {
                            runScheduleSkill { try SkillInstaller.schedule.install() }
                        }
                    }
                    if scheduleSkill != .missing {
                        Button("Remove Skill") { runScheduleSkill { try SkillInstaller.schedule.uninstall() } }
                    }
                }
                if let scheduleSkillError { Text(scheduleSkillError).foregroundStyle(.red).font(.caption) }
            }
            if AppStore.shared.sandboxesAvailable {
                SandboxSettingsSection()
            }
            Section("Other agents") {
                Text("Sessions without hooks use output activity: Working while output flows, Ready after 2 s of silence. Notifications are only sent for hook-driven sessions.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func runCodex(_ op: () throws -> Void) {
        do {
            try op()
            codexError = nil
        } catch {
            codexError = error.localizedDescription
        }
        codex = CodexHookInstaller.isInstalled()
    }

    private func runOpenCode(_ op: () throws -> Void) {
        do {
            try op()
            openCodeError = nil
        } catch {
            openCodeError = error.localizedDescription
        }
        openCode = OpenCodePluginInstaller.state()
    }

    private func setMCPDefault(_ server: ClaudeMCP.Server, on: Bool) {
        do {
            try ClaudeMCP.setOffByDefault(server.name, !on)
            mcpError = nil
        } catch {
            mcpError = error.localizedDescription
        }
        mcpServers = ClaudeMCP.globalServers()
    }

    private func runScheduleSkill(_ op: () throws -> Void) {
        do {
            try op()
            scheduleSkillError = nil
        } catch {
            scheduleSkillError = error.localizedDescription
        }
        scheduleSkill = SkillInstaller.schedule.state()
    }

    private func runSkill(_ op: () throws -> Void) {
        do {
            try op()
            skillError = nil
        } catch {
            skillError = error.localizedDescription
        }
        skill = SkillInstaller.swarm.state()
    }

    private func run(_ op: () throws -> Void) {
        do {
            try op()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        installed = ClaudeHookInstaller.isInstalled
    }
}

private struct TerminalSettings: View {
    @AppStorage("terminalTheme") private var themeID = "graphite"
    @AppStorage("terminalFontFamily") private var fontFamily = ""
    @AppStorage("terminalFontSize") private var fontSize = 13.0
    @AppStorage("optionAsMeta") private var optionAsMeta = true
    @AppStorage("terminalGPU") private var gpu = true
    @AppStorage("notificationsEnabled") private var notifications = true
    @State private var families: [String] = []

    var body: some View {
        Form {
            Section("Theme") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(TerminalTheme.all) { theme in
                        ThemeCard(theme: theme, selected: theme.id == themeID) { themeID = theme.id }
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Font") {
                Picker("Family", selection: $fontFamily) {
                    Text("SF Mono (system)").tag("")
                    ForEach(families, id: \.self) { Text($0).tag($0) }
                }
                Stepper("Size: \(Int(fontSize)) pt", value: $fontSize, in: 9...24)
                Text("The quick brown fox → 0O 1lI {}[]")
                    .font(SwiftUI.Font(TerminalFont.make(family: fontFamily, size: fontSize)))
                    .foregroundStyle(SwiftUI.Color(hex: TerminalTheme.named(themeID).foreground))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(TerminalTheme.named(themeID).backgroundColor))
            }
            Section("Behavior") {
                Toggle("Option key sends Meta (Esc+)", isOn: $optionAsMeta)
                Toggle("Desktop notifications", isOn: $notifications)
            }
            Section {
                Toggle("Draw terminals with the GPU", isOn: $gpu)
            } header: {
                Text("Performance")
            } footer: {
                Text("Uses much less CPU while agents are working. Turn it off if text looks wrong.")
            }
        }
        .formStyle(.grouped)
        .onAppear { if families.isEmpty { families = TerminalFont.families } }
        .onChange(of: themeID) { _, _ in AppStore.shared.terminals.applyPrefs() }
        .onChange(of: fontFamily) { _, _ in AppStore.shared.terminals.applyPrefs() }
        .onChange(of: fontSize) { _, _ in AppStore.shared.terminals.applyPrefs() }
        .onChange(of: optionAsMeta) { _, _ in AppStore.shared.terminals.applyPrefs() }
        .onChange(of: gpu) { _, _ in AppStore.shared.terminals.applyPrefs() }
    }
}

/// Theme preview: background, a prompt line and the 8 normal ANSI colors.
private struct ThemeCard: View {
    let theme: TerminalTheme
    let selected: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 8) {
                Text("~/dev ❯ ls")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(SwiftUI.Color(hex: theme.foreground))
                HStack(spacing: 3) {
                    ForEach(Array(theme.ansi.prefix(8).enumerated()), id: \.offset) { _, c in
                        RoundedRectangle(cornerRadius: 2).fill(SwiftUI.Color(hex: c)).frame(width: 14, height: 10)
                    }
                }
                Text(theme.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SwiftUI.Color(hex: theme.foreground))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(theme.backgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(selected ? SwiftUI.Color.white : .white.opacity(0.12), lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct GeneralSettings: View {
    @State private var updater = Updater.shared
    @State private var language = AppLanguage.current
    @State private var languageChanged = false
    @State private var hostNote: String?
    @AppStorage(MenuBarItem.defaultsKey) private var showMenuBarIcon = true
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section("Language") {
                Picker("Language", selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) }
                }
                .onChange(of: language) { _, l in
                    AppLanguage.set(l)
                    languageChanged = true
                }
                if languageChanged {
                    HStack {
                        Text("The language changes after restarting. Sessions keep running.")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.secondaryText)
                        Spacer()
                        Button("Restart Terminaly") { AppLanguage.relaunch() }
                            .buttonStyle(PrimaryButtonStyle(compact: true))
                    }
                }
            }
            Section("Menu bar") {
                Toggle("Show icon in the menu bar", isOn: $showMenuBarIcon)
                Text("Shows the sessions that need input and answers permission requests without opening the window. While it is shown, closing the window keeps Terminaly running.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Updates") {
            LabeledContent("Version", value: Updater.currentVersion)
            if updater.isAvailable {
                Toggle("Check for updates automatically", isOn: Binding(
                    get: { updater.automaticallyChecksForUpdates },
                    set: { updater.automaticallyChecksForUpdates = $0 }
                ))
                Toggle("Download and install updates automatically", isOn: Binding(
                    get: { updater.automaticallyDownloadsUpdates },
                    set: { updater.automaticallyDownloadsUpdates = $0 }
                ))
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
                Text("Running sessions keep going during an update; they live in the tly host.")
                    .font(.caption).foregroundStyle(.secondary)
                if FileManager.default.fileExists(atPath: UpdateDiagnostics.logURL.path) {
                    Button("Show Update Log") {
                        NSWorkspace.shared.activateFileViewerSelecting([UpdateDiagnostics.logURL])
                    }
                }
            } else {
                Text("Updates are only available in the bundled app (scripts/bundle.sh).")
                    .foregroundStyle(.secondary)
            }
            }
            Section("Session host (tly)") {
                HStack {
                    Button("Restart Session Host…") {
                        hostNote = nil
                        store.confirmRestartHost { resumed in
                            hostNote = String(localized: "Restarted. Sessions resumed: \(resumed).")
                        }
                    }
                    if let hostNote {
                        Text(hostNote).font(Theme.Font.caption).foregroundStyle(Theme.secondaryText)
                    }
                }
                Text("After an update, the host keeps running the old version until it is restarted. Restarting stops every running session; agents with a saved conversation are resumed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("Buy Me a Coffee ☕") { openURL(Links.buyMeACoffee) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct WebSettings: View {
    @State private var web = WebAccess.shared
    @State private var port = ""
    @State private var showToken = false
    @State private var copied: String?
    @State private var settingPassword = false
    @State private var password = ""
    @State private var passwordRejected = false
    @State private var newOrigin = ""
    @State private var originRejected = false

    var body: some View {
        Form {
            Section {
                Toggle("Open sessions from a browser on the local network", isOn: Binding(
                    get: { web.config.enabled },
                    set: { web.setEnabled($0) }
                ))
                LabeledContent("Status") {
                    if web.config.enabled && web.isRunning {
                        Text("Running").foregroundStyle(SessionStatus.idle.dot)
                    } else {
                        Text("Off").foregroundStyle(Theme.secondaryText)
                    }
                }
                if let error = web.error {
                    Text(error).font(Theme.Font.caption).foregroundStyle(.red)
                }
                Text("Anyone with the token can type into your sessions and approve permissions. The connection is not encrypted: use it only on your own network or through your VPN, and never forward the port to the internet.")
                    .font(Theme.Font.caption).foregroundStyle(Theme.secondaryText)
            }

            if web.config.enabled {
                Section("Address") {
                    ForEach(addresses, id: \.self) { url in
                        HStack {
                            Text(url).font(Theme.Font.mono).textSelection(.enabled)
                            Spacer()
                            copyButton(url, key: url)
                        }
                    }
                    HStack {
                        Text("Port")
                        TextField("", text: $port)
                            .frame(width: 80)
                            .onSubmit { applyPort() }
                        Button("Apply") { applyPort() }
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                            .disabled(Int(port) == web.config.port || !(1024...65535).contains(Int(port) ?? 0))
                    }
                }

                Section("Access token") {
                    HStack {
                        Text(showToken ? web.config.token : String(repeating: "•", count: 24))
                            .font(Theme.Font.mono)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            showToken.toggle()
                        } label: {
                            Image(systemName: showToken ? "eye.slash" : "eye")
                        }
                        .buttonStyle(IconButtonStyle())
                        .help(showToken ? LocalizedStringKey("Hide token") : LocalizedStringKey("Show token"))
                        .accessibilityLabel(showToken ? LocalizedStringKey("Hide token") : LocalizedStringKey("Show token"))
                        copyButton(web.config.token, key: "token")
                    }
                    HStack {
                        if let first = addresses.first {
                            Button("Copy Link with Token") {
                                copy("\(first)/#\(web.config.linkFragment)", key: "link")
                            }
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                            if copied == "link" {
                                Text("Copied").font(Theme.Font.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        Spacer()
                        Button("Set Password…") {
                            password = ""
                            passwordRejected = false
                            settingPassword.toggle()
                        }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                        Button("New Token") { web.regenerateToken() }
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                    }
                    if settingPassword {
                        HStack {
                            SecureField("New password", text: $password)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(applyPassword)
                            Button("Save", action: applyPassword)
                                .buttonStyle(PrimaryButtonStyle(compact: true))
                        }
                        Text("At least 12 characters. It replaces the token and signs out every browser. Use one made for this, not one you use elsewhere: it is kept on this Mac as written and travels unencrypted.")
                            .font(Theme.Font.caption)
                            .foregroundStyle(passwordRejected ? Theme.removed : Theme.secondaryText)
                    }
                    Text("The link signs the browser in without typing the token (with passkeys, it still asks for one). A new token signs out every browser.")
                        .font(Theme.Font.caption).foregroundStyle(Theme.secondaryText)
                }

                WebDevicesSection()

                Section("Other machines") {
                    ForEach(web.config.allowedOrigins ?? [], id: \.self) { origin in
                        HStack {
                            Text(origin).font(Theme.Font.mono).textSelection(.enabled)
                            Spacer()
                            Button { web.removeOrigin(origin) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(IconButtonStyle())
                                .help("Remove")
                                .accessibilityLabel("Remove")
                        }
                    }
                    HStack {
                        TextField("Page address", text: $newOrigin, prompt: Text(verbatim: "http://my-mac:7878"))
                            .onSubmit(applyOrigin)
                        Button("Allow", action: applyOrigin)
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                            .disabled(newOrigin.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Text("To see this Mac from the page of another machine, allow here the address that page opens with. It also needs this Mac's token.")
                        .font(Theme.Font.caption)
                        .foregroundStyle(originRejected ? Theme.removed : Theme.secondaryText)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { port = String(web.config.port) }
    }

    private var addresses: [String] {
        (web.bonjourURL.map { [$0] } ?? []) + web.urls
    }

    private func applyPassword() {
        passwordRejected = !web.setPassword(password)
        guard !passwordRejected else { return }
        password = ""
        settingPassword = false
    }

    private func applyOrigin() {
        originRejected = !web.allowOrigin(newOrigin)
        if !originRejected { newOrigin = "" }
    }

    private func applyPort() {
        guard let p = Int(port) else { return }
        web.setPort(p)
        port = String(web.config.port)
    }

    private func copyButton(_ value: String, key: String) -> some View {
        Button {
            copy(value, key: key)
        } label: {
            Image(systemName: copied == key ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(IconButtonStyle())
        .help("Copy")
        .accessibilityLabel("Copy")
    }

    private func copy(_ value: String, key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        copied = key
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if copied == key { copied = nil } }
    }
}

/// Who is signed in on the web page, and the passkeys it asks for. They are added on the page, which is
/// where the phone or the browser that holds them is, and removed here.
private struct WebDevicesSection: View {
    @State private var web = WebAccess.shared
    @State private var removing: WebAuth.Passkey?

    var body: some View {
        Section("Passkeys") {
            if web.auth.damaged {
                Text("The file with the passkeys cannot be read, so nobody can sign in. Resetting it removes the passkeys and signs out every browser.")
                    .font(Theme.Font.caption).foregroundStyle(Theme.removed)
                Button("Reset") { web.resetAuth() }.buttonStyle(SecondaryButtonStyle(compact: true))
            }
            ForEach(web.auth.passkeys) { passkey in
                row(passkey.name, detail: Text(verbatim: passkey.rpID), help: "Remove passkey") { removing = passkey }
            }
            if !web.auth.passkeys.isEmpty {
                HStack {
                    Button("Allow One Sign-in Without Passkey") { web.letOneIn() }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                    if let until = web.auth.openUntil, until > Date() {
                        Text("Open until \(until.formatted(date: .omitted, time: .shortened))")
                            .font(Theme.Font.caption).foregroundStyle(Theme.secondaryText)
                    }
                }
                Text("Signing in needs the password and one of these passkeys, and each browser does it again after 30 days. To let in a device or an address that has none, allow one sign-in with only the password during five minutes, then add its passkey there.")
                    .font(Theme.Font.caption).foregroundStyle(Theme.secondaryText)
            } else if !web.auth.damaged {
                Text("Off: the password is enough. To ask for Face ID, Touch ID or a security key as well, open the page over HTTPS and choose Passkeys… in the menu of its title.")
                    .font(Theme.Font.caption).foregroundStyle(Theme.secondaryText)
            }
        }
        .task {
            // The page adds devices and passkeys while this is on screen.
            while !Task.isCancelled {
                web.refreshAuth()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .confirmationDialog("Remove this passkey?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            presenting: removing) { passkey in
            Button("Remove", role: .destructive) { web.removePasskey(passkey) }
        } message: { _ in
            if web.auth.passkeys.count == 1 {
                Text("It is the last one: from then on the password alone is enough to sign in. The browsers that used it are signed out.")
            } else {
                Text("The browsers that used it are signed out.")
            }
        }
        Section("Signed-in browsers") {
            let devices = web.auth.devices.filter { $0.expiresAt > Date() }.sorted { $0.lastSeen > $1.lastSeen }
            if devices.isEmpty {
                Text("None.").foregroundStyle(Theme.secondaryText)
            }
            ForEach(devices) { device in
                row(device.name, detail: Text("Last signed in \(device.lastSeen.formatted(.relative(presentation: .named)))"),
                    help: "Sign out") { web.revoke(device) }
            }
        }
    }

    private func row(_ name: String, detail: Text, help: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                detail.font(Theme.Font.caption).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Button(action: action) { Image(systemName: "minus.circle") }
                .buttonStyle(IconButtonStyle())
                .help(help)
                .accessibilityLabel(help)
        }
    }
}

/// Docker sandboxes: the status bridge (`tly sbx-bridge`, an MCP server registered in sbx) is how a sandboxed
/// agent reports Working / Needs input / finished: the hooks inside the microVM cannot reach the Mac.
private struct SandboxSettingsSection: View {
    /// nil while sbx is asked.
    @State private var registered: Bool?
    @State private var error: String?
    @State private var working = false

    var body: some View {
        Section("Sandboxes") {
            LabeledContent("Status bridge") {
                switch registered {
                case .some(true): Text("Registered").foregroundStyle(.green)
                case .some(false): Text("Not registered").foregroundStyle(.secondary)
                case .none: ProgressView().controlSize(.small)
                }
            }
            Text("Sandbox sessions report Working / Needs input / finished through it, an MCP server registered in Docker Sandboxes (sbx mcp). Restart running sandbox sessions after installing.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                if registered == false {
                    Button("Install Bridge") { run { try Sandbox.addBridge(executable: $0) } }
                }
                if registered == true {
                    Button("Remove Bridge") { run { _ in try Sandbox.removeBridge() } }
                }
            }
            .disabled(working)
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .task { run(nil) }
    }

    /// Runs `op` (if any) and asks sbx again, off the main thread. daemon.json follows what sbx says,
    /// however the bridge got there: new sandbox sessions load it only when it is set.
    private func run(_ op: ((String) throws -> Void)?) {
        working = true
        let tly = DaemonClient.tlyPath
        Task {
            let (found, failure) = await Task.detached { () -> (Bool?, String?) in
                var failure: String?
                do { try op?(tly) } catch { failure = error.localizedDescription }
                do {
                    let now = try Sandbox.bridgeRegistered()
                    var config = DaemonConfig.load()
                    if (config.sandboxBridge == true) != now {
                        config.sandboxBridge = now ? true : nil
                        try config.save()
                    }
                    return (now, failure)
                } catch {
                    return (nil, failure ?? error.localizedDescription)
                }
            }.value
            registered = found ?? false
            error = failure
            working = false
        }
    }
}
