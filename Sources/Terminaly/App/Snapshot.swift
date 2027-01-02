import AppKit
import TerminalyKit
import SwiftUI
import TerminalyKit

/// Debug aid: `TERMINALY_SNAPSHOT_DIR=/tmp/x Terminaly` renders the main window into PNGs
/// (one per workspace, max 3) and quits. The app draws its own window, so no screen-recording
/// permission is needed.
@MainActor
enum Snapshot {
    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["TERMINALY_SNAPSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            // SwiftTerm pauses drawing while its window is occluded: bring it to the front.
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first { $0.isVisible }?.orderFrontRegardless()
            let store = AppStore.shared
            let env = ProcessInfo.processInfo.environment
            // Optional live shell so terminal colors show up in the capture.
            store.selectWorkspace(at: 0)
            if let cmd = env["TERMINALY_SNAPSHOT_SHELL"], let project = store.visibleProjects.first {
                store.closePane()
                store.newSession(preset: Preset(label: "Shell", command: cmd), in: project)
                try? await Task.sleep(for: .seconds(3))
            }
            if let q = env["TERMINALY_SNAPSHOT_FILTER"] {
                SidebarFilterState.shared.filter.query = q
                SidebarFilterState.shared.requestFocus()
            }
            if env["TERMINALY_SNAPSHOT_SWARM"] != nil, let boss = store.sessions.first(where: { !store.workers(of: $0.id).isEmpty }) {
                store.showSwarm(boss.id)
                try? await Task.sleep(for: .seconds(1.5))
            }
            for i in 0..<min(store.workspaces.count, 3) {
                store.selectWorkspace(at: i)
                try? await Task.sleep(for: .seconds(1.2))
                capture(to: url.appendingPathComponent("workspace-\(i).png"))
            }
            if let pt = env["TERMINALY_CLICK_AT"]?.split(separator: ",").compactMap({ Double($0) }), pt.count == 2,
               let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) {
                // Simulated click at window-top-left coordinates (points), then report what opened.
                let p = NSPoint(x: pt[0], y: w.contentLayoutRect.maxY - pt[1] + (w.frame.height - w.contentLayoutRect.maxY))
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        w.sendEvent(e)
                    }
                }
                try? await Task.sleep(for: .seconds(1))
                let names = NSApp.windows.filter(\.isVisible).map { String(describing: type(of: $0)) }
                FileHandle.standardError.write(Data("click: windows=\(names) collapsed=\(store.projects.map { "\($0.name)=\($0.collapsed)" })\n".utf8))
                capture(to: url.appendingPathComponent("after-click.png"))
                // Popovers are separate windows the main capture doesn't include.
                if let pop = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }),
                   let v = pop.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: url.appendingPathComponent("popover.png"))
                }
            }
            if env["TERMINALY_SNAPSHOT_WORKTREE"] != nil {
                store.selectWorkspace(at: 0)
                try? await Task.sleep(for: .seconds(1))
                if let p = store.visibleProjects.first(where: { store.gitProjects.contains($0.id) }) {
                    store.worktreeRequestProjectID = p.id
                    try? await Task.sleep(for: .seconds(1.5))
                    if let sheet = NSApp.windows.first(where: { $0.isSheet && $0.isVisible }),
                       let v = sheet.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: url.appendingPathComponent("sheet.png"))
                    }
                    store.worktreeRequestProjectID = nil
                }
            }
            if env["TERMINALY_SNAPSHOT_CHANGES"] != nil {
                store.selectWorkspace(at: 0)
                try? await Task.sleep(for: .seconds(1))
                if let s = store.sessions.first(where: { !$0.archived && store.canShowChanges($0) }) {
                    store.changesSessionID = s.id
                    try? await Task.sleep(for: .seconds(2))
                    if let sheet = NSApp.windows.first(where: { $0.isSheet && $0.isVisible }),
                       let v = sheet.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: url.appendingPathComponent("changes.png"))
                    }
                    store.changesSessionID = nil
                }
            }
            if let text = env["TERMINALY_SNAPSHOT_BROADCAST"] {
                store.selectWorkspace(at: 0)
                BroadcastState.shared.previewStoppedSessions = true
                BroadcastState.shared.previewText = text
                BroadcastState.shared.isPresented = true
                try? await Task.sleep(for: .seconds(1.5))
                if let sheet = NSApp.windows.first(where: { $0.isSheet && $0.isVisible }),
                   let v = sheet.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: url.appendingPathComponent("broadcast.png"))
                }
                BroadcastState.shared.isPresented = false
            }
            renderMenus(to: url.appendingPathComponent("menus.png"))
            if let topic = env["TERMINALY_SNAPSHOT_HELP"] { renderHelp(topic: topic, to: url.appendingPathComponent("help.png")) }
            if env["TERMINALY_SNAPSHOT_SANDBOXES"] != nil { renderSandboxes(to: url.appendingPathComponent("sandboxes.png")) }
            if env["TERMINALY_SNAPSHOT_CRONS"] != nil { renderCrons(to: url.appendingPathComponent("crons.png")) }
            if env["TERMINALY_SNAPSHOT_IDEAS"] != nil { renderIdeas(to: url.appendingPathComponent("ideas.png")) }
            if env["TERMINALY_SNAPSHOT_MENUBAR"] != nil { MenuBarItem.renderPreview(to: url.appendingPathComponent("menubar.png")) }
            if env["TERMINALY_SETTINGS_TAB"] != nil {
                // The app menu's "Settings…" (⌘,) item opens the SwiftUI Settings scene.
                if let appMenu = NSApp.mainMenu?.items.first?.submenu,
                   let item = appMenu.items.first(where: { $0.keyEquivalent == "," }),
                   let action = item.action {
                    NSApp.sendAction(action, to: item.target, from: item)
                }
                try? await Task.sleep(for: .seconds(1.5))
                if let w = NSApp.windows.first(where: { $0.isVisible && $0.title != "Terminaly" && $0.contentView != nil }),
                   let v = w.contentView?.superview ?? w.contentView {
                    // What is below the fold: the same points a person would scroll.
                    if let y = env["TERMINALY_SETTINGS_SCROLL"].flatMap(Double.init), let scroll = allSubviews(of: v).compactMap({ $0 as? NSScrollView }).first {
                        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                        scroll.reflectScrolledClipView(scroll.contentView)
                        try? await Task.sleep(for: .seconds(0.5))
                    }
                    if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: url.appendingPathComponent("settings.png"))
                    }
                }
            }
            AppStore.shared.terminals.stopAll()
            try? await Task.sleep(for: .milliseconds(300))
            exit(0)
        }
    }

    /// Popovers live in their own windows, so render their content directly.
    private static func renderMenus(to url: URL) {
        let store = AppStore.shared
        guard let ws = store.currentWorkspace else { return }
        let view = HStack(alignment: .top, spacing: 24) {
            PopoverMenu(width: 280) {
                MenuSectionLabel(title: "New session in project")
                ForEach(Array(store.presets.enumerated()), id: \.element.id) { i, p in
                    MenuRow(title: "\(p.label)", icon: p.symbol, subtitle: p.command.isEmpty ? String(localized: "login shell") : p.command,
                            shortcut: i == 0 ? "⌘T" : nil) {}
                }
                if store.sandboxesAvailable, let project = store.visibleProjects.first {
                    MenuDivider()
                    SandboxPresetRows(project: project)
                }
            }
            PopoverMenu(width: 260) {
                MenuRow(title: "Rename…", icon: "pencil") {}
                MenuDivider()
                MenuSectionLabel(title: "Icon")
                SymbolGrid(symbols: Workspace.symbols, selected: ws.symbol) { _ in }
                MenuSectionLabel(title: "Color")
                ColorSwatchRow(selected: ws.color) { _ in }
                MenuDivider()
                MenuRow(title: "New Workspace", icon: "plus.rectangle.on.rectangle", shortcut: "⇧⌘N") {}
                MenuRow(title: "Delete Workspace", icon: "trash", destructive: true) {}
            }
            if let session = store.sessions.first {
                PopoverMenu(width: 250) {
                    MenuRow(title: "Restart", icon: "arrow.clockwise") {}
                    MCPMenuSection(session: session, preview: [
                        .init(name: "figma", label: "figma", source: .local, enabled: true),
                        .init(name: "plugin:browser:devtools", label: "devtools", source: .plugin("browser"), enabled: false),
                        .init(name: "notes", label: "notes", source: .user, enabled: true),
                    ])
                    MenuRow(title: "Archive", icon: "archivebox", shortcut: "⇧⌘⌫") {}
                }
            }
        }
        .padding(24)
        .background(Theme.elevated)
        .environment(store)
        .environment(\.workspaceAccent, store.accent.color)
        .tint(store.accent.color)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    /// The "Sandboxes" sheet with made-up sandboxes (sbx is not run): one shown by a saved sandbox
    /// session if there is one, one on a worktree and one with no session.
    private static func renderSandboxes(to url: URL) {
        let store = AppStore.shared
        guard let project = store.visibleProjects.first else { return }
        let shown = store.sessions.first { $0.projectID == project.id && $0.sandbox != nil }
        let worktree = store.sessions.first { $0.projectID == project.id && $0.worktreePath != nil }
        let wtFolder = worktree?.worktreePath ?? project.path + ".worktrees/feat-login"
        let rows: [(name: String, agent: String, status: String, folder: String, session: UUID?)] = [
            (shown?.sandbox ?? "\(Sandbox.sanitize(project.name))-1a2b3c4d", "claude", "running", project.path, shown?.id),
            ("feat-login-9f8e7d6c", "codex", "stopped", wtFolder, nil),
            ("\(Sandbox.sanitize(project.name))-0042abcd", "claude", "stopped", project.path, nil),
        ]
        // Built the way `sbx ls` is read: Sandbox.Info has no public initializer.
        let json = rows.map { ["name": $0.name, "agent": $0.agent, "status": $0.status, "workspaces": [$0.folder]] as [String: Any] }
        let infos = Sandbox.parseList((try? JSONSerialization.data(withJSONObject: json)) ?? Data())
        let boxes = zip(infos, rows).map { AppStore.ProjectSandbox(info: $0, sessionID: $1.session, folder: $1.folder) }
        let host = NSHostingView(rootView: SandboxesView(project: project, preview: boxes).environment(store))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func renderIdeas(to url: URL) {
        let store = AppStore.shared
        guard let project = store.visibleProjects.first else { return }
        var ready = Idea(folder: project.path, text: "Dark mode for the settings page, with a switch that remembers the choice")
        ready.brief = "Goal: add a dark theme to the settings page and a switch that keeps the choice between visits.\nScope: settings.css and settings.js; the rest of the site stays as it is.\nSteps:\n- colour tokens for both themes\n- the switch, stored in localStorage\nCheck: npm test"
        ready.state = .ready
        var asked = Idea(folder: project.path, text: "Export the report")
        asked.questions = "1. To which format: PDF, CSV or both?\n2. The whole report or only the visible rows?"
        asked.thread = [Idea.Note(who: .model, text: asked.questions ?? "")]
        var launched = Idea(folder: project.path, text: "Retry failed uploads three times before giving up")
        launched.state = .launched
        launched.branch = launched.branchName
        launched.thread = [Idea.Note(who: .agent, text: "Uploads now retry three times, one second apart. Ran npm test: 42 passed. Left open: the retry count is fixed."),
                           Idea.Note(who: .me, text: "Make the count a setting, default three"),
                           Idea.Note(who: .agent, text: "Added uploads.retries to the settings, default 3, with a test. npm test: 43 passed.")]
        launched.changes = Idea.Changes(commits: 2, files: 3, added: 58, removed: 4, uncommitted: false)
        var done = Idea(folder: project.path, text: "Sort the list by date")
        done.state = .done
        let host = NSHostingView(rootView: IdeasView(project: project, preview: ProcessInfo.processInfo.environment["TERMINALY_SNAPSHOT_IDEAS"] == "2" ? [asked, ready, done] : [launched, ready, asked, done]).environment(store))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func renderCrons(to url: URL) {
        let store = AppStore.shared
        guard let project = store.visibleProjects.first else { return }
        let now = Date()
        var daily = CronJob(folder: project.path, title: "Dependency check", purpose: "Look for outdated or vulnerable packages every morning and open an issue if something needs attention.",
                            schedule: "0 9 * * 1-5", command: "claude", prompt: "Run the dependency audit, summarize what changed since yesterday and open an issue for anything critical.")
        daily.nextRun = CronExpression("0 9 * * 1-5")?.next(after: now)
        daily.lastRun = now.addingTimeInterval(-86_400)
        daily.runs = 12
        var once = CronJob(folder: project.path, title: "Deploy after the freeze", purpose: "The release was held until Monday: deploy then and report.",
                           at: now.addingTimeInterval(2 * 86_400), command: "claude", prompt: "Deploy the release branch to production and report the result.")
        once.nextRun = once.at
        var off = CronJob(folder: project.path, title: "Nightly backup", purpose: "Dump the database to the backups folder.",
                          schedule: "30 2 * * *", command: "./scripts/backup.sh", enabled: false)
        off.lastRun = now.addingTimeInterval(-5 * 86_400)
        off.lastError = "skipped: the previous run is still working"
        off.runs = 40
        let host = NSHostingView(rootView: CronsView(project: project, preview: [daily, once, off]).environment(store))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// The help window is a scene of its own; here its view is drawn offscreen at a fixed size.
    private static func renderHelp(topic: String, to url: URL) {
        let size = NSSize(width: 860, height: 1400)
        let host = NSHostingView(rootView: HelpView(initialTopic: topic).environment(AppStore.shared))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func capture(to url: URL) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        // cacheDisplay skips layer-only paint (SwiftTerm draws its background as layer.backgroundColor):
        // re-composite each terminal as background fill + its own cached drawing.
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            for term in allSubviews(of: view).compactMap({ $0 as? AgentTerminalView }) {
                guard let termRep = term.bitmapImageRepForCachingDisplay(in: term.bounds) else { continue }
                term.cacheDisplay(in: term.bounds, to: termRep)
                var frame = term.convert(term.bounds, to: view)
                if view.isFlipped { frame.origin.y = view.bounds.height - frame.maxY }
                term.nativeBackgroundColor.setFill()
                frame.fill()
                termRep.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func allSubviews(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap(allSubviews)
    }
}
