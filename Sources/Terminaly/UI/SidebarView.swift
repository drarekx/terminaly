import SwiftUI
import TerminalyKit
import UniformTypeIdentifiers
import TerminalyKit

/// Sidebar = horizontal pager with one page per workspace (swipe with two fingers),
/// each tinted with its workspace color, plus a footer with workspace icon dots.
struct SidebarView: View {
    @Environment(AppStore.self) private var store
    @State private var scrolledID: UUID?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(store.workspaces) { ws in
                            WorkspacePage(workspace: ws, topInset: geo.safeAreaInsets.top)
                                .containerRelativeFrame(.horizontal)
                                .id(ws.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $scrolledID)
                .scrollIndicators(.never)
                .frame(width: geo.size.width)
                .ignoresSafeArea(edges: .vertical)

                // Pinned to the column width: a wider footer used to widen the whole sidebar and
                // push every row's trailing "+" out of view.
                SidebarFooter()
                    .frame(width: geo.size.width)
            }
        }
        .onAppear {
            scrolledID = store.selectedWorkspaceID
            // The pager may not be laid out yet on first appearance.
            DispatchQueue.main.async { scrolledID = store.selectedWorkspaceID }
        }
        // Swipe settled on another page → switch workspace.
        .onChange(of: scrolledID) { _, id in
            if let id, id != store.selectedWorkspaceID { store.selectWorkspace(id) }
        }
        // Switched elsewhere (dots, keyboard, palette) → glide the pager there.
        .onChange(of: store.selectedWorkspaceID) { _, id in
            guard scrolledID != id else { return }
            withAnimation(.smooth(duration: 0.35)) { scrolledID = id }
        }
        .onChange(of: store.workspaces.count) { _, _ in
            withAnimation(.smooth(duration: 0.35)) { scrolledID = store.selectedWorkspaceID }
        }
    }
}

private struct ListedProject: Identifiable {
    let project: Project
    let rows: [(session: Session, isWorker: Bool)]
    var id: UUID { project.id }
}

/// One workspace: tinted background, title, project list.
private struct WorkspacePage: View {
    @Environment(AppStore.self) private var store
    let workspace: Workspace
    let topInset: CGFloat
    @State private var showArchived = false
    @AppStorage("homeSessionsCollapsed") private var homeCollapsed = false

    private var projects: [Project] { store.projects(in: workspace) }
    private var filter: SessionFilter { SidebarFilterState.shared.filter }
    /// Each project's rows; while filtering, projects without a match are left out.
    private var listed: [ListedProject] {
        let filter = filter
        guard filter.isActive else {
            // The sessions in no project go last, in every workspace, and only when there are any.
            return projects.map { ListedProject(project: $0, rows: store.sidebarSessions(in: $0)) }
                + (hasHomeSessions ? [ListedProject(project: .home, rows: store.sidebarSessions(in: .home))] : [])
        }
        return (projects + [.home]).compactMap { p in
            let rows = filter.rows(store.sidebarGroups(in: p), projectName: p.name)
            return rows.isEmpty ? nil : ListedProject(project: p, rows: rows)
        }
    }
    private var hasHomeSessions: Bool { !store.sessions(in: .home).isEmpty }
    private var archived: [Session] {
        let ids = Set((projects + [.home]).map(\.id))
        return store.sessions.filter { $0.archived && ids.contains($0.projectID) }
    }

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceTitle(workspace: workspace)
                .padding(.top, topInset + 6)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)

            if !projects.isEmpty || hasHomeSessions {
                SidebarFilterBar(workspace: workspace)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }

            // Selection is drawn by SessionRow itself (design: white 10 % + workspace ring),
            // so the native, inactive-window-black highlight is not used.
            List {
                let filtering = filter.isActive
                ForEach(listed) { entry in
                    let project = entry.project
                    let rows = entry.rows
                    Section {
                        // While filtering, matches show even in collapsed projects.
                        if filtering || !(project.id == Project.home.id ? homeCollapsed : project.collapsed) {
                            ForEach(rows, id: \.session.id) { item in
                                selectableRow(item.session, isWorker: item.isWorker)
                                    .contextMenu { sessionMenu(item.session) }
                            }
                            if rows.isEmpty {
                                Text("No sessions")
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.tertiaryText)
                                    .listRowBackground(Color.clear)
                            }
                        }
                    } header: {
                        if project.id == Project.home.id {
                            HomeHeader(collapsed: $homeCollapsed, count: rows.count, filtering: filtering)
                        } else {
                            ProjectHeader(project: project, matches: filtering ? rows.count : nil)
                        }
                    }
                }

                if filtering && listed.isEmpty && (!projects.isEmpty || hasHomeSessions) {
                    SidebarNoMatches()
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                if !archived.isEmpty && !filtering {
                    Section(isExpanded: $showArchived) {
                        ForEach(archived) { session in
                            selectableRow(session)
                                .contextMenu {
                                    Button("Restore") { store.show(session.id) }
                                    Button("Delete", role: .destructive) { store.confirmDeleteSession(session.id) }
                                }
                        }
                    } header: {
                        Text("Archived (\(archived.count))")
                            .font(Theme.Font.label)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                // Room so the last rows can scroll above the footer.
                Color.clear.frame(height: 56).listRowSeparator(.hidden)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .tint(workspace.color.color)
            .overlay {
                if projects.isEmpty && !hasHomeSessions {
                    ContentUnavailableView {
                        Label("No Projects", systemImage: "folder.badge.plus")
                    } description: {
                        Text("Add a folder or drop one here. Drag a project onto a workspace icon below to move it.")
                    } actions: {
                        Button("Add Project…") { store.addProjectWithPanel() }
                            .buttonStyle(PrimaryButtonStyle())
                        Button("New Project…") { store.newProjectWithPanel() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(.bottom, 56)
                }
            }
        }
        .background { Theme.sidebar(workspace.color) }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.hasDirectoryPath else { return }
                    DispatchQueue.main.async {
                        let p = store.addProject(at: url)
                        store.moveProject(p.id, to: workspace.id)
                    }
                }
            }
            return true
        }
    }

    private func selectableRow(_ session: Session, isWorker: Bool = false) -> some View {
        SidebarSessionRow(session: session, workspace: workspace, isWorker: isWorker)
            .listRowInsets(EdgeInsets(top: 1, leading: 4, bottom: 1, trailing: 4))
            .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private func sessionMenu(_ session: Session) -> some View {
        Button("Rename…") { store.renamingSessionID = session.id }
        Button("Restart") { store.confirmRestart(session.id) }
        if store.terminals.isRunning(session.id) {
            if session.status == .paused {
                Button("Continue") { store.unpause(session.id) }
            } else {
                Button("Pause") { store.pause(session.id) }
            }
            Button("Stop") { store.stop(session.id) }
        }
        // Pin and Clear Context.
        if session.pinned {
            Button("Unpin") { store.togglePinned(session.id) }
        } else {
            Button("Pin to Top") { store.togglePinned(session.id) }
        }
        if store.offersClearContext(session) {
            Button("Clear Context") { store.confirmClearContext(session.id) }
                .disabled(!store.canClearContext(session))
        }
        Divider()
        Button("Split Right With This") {
            store.split(.horizontal)
            store.show(session.id)
        }
        if store.canShowChanges(session) {
            Button("Show Changes…") { store.changesSessionID = session.id }
        }
        if !store.workers(of: session.id).isEmpty {
            Button("Show Swarm") { store.showSwarm(session.id) }
            if !store.finishedWorkers(of: session.id).isEmpty {
                Button("Remove Finished Workers…") { confirmRemoveFinishedWorkers(of: session, store: store) }
            }
        }
        Divider()
        Button("Archive") { store.confirmArchive(session.id) }
        Button("Delete", role: .destructive) { store.confirmDeleteSession(session.id) }
    }
}

/// Over the sessions in no project: nothing to configure, only folded and added to.
private struct HomeHeader: View {
    @Environment(AppStore.self) private var store
    @Binding var collapsed: Bool
    let count: Int
    let filtering: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: collapsed && !filtering ? "chevron.right" : "chevron.down")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 12)
            Text("No project")
                .textCase(.uppercase)
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            Spacer()
            Text("\(count)")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.tertiaryText)
            Button { store.newHomeShell() } label: { Image(systemName: "plus") }
                .buttonStyle(IconButtonStyle(size: 24))
                .help("Terminal in Home Folder")
                .accessibilityLabel("Terminal in Home Folder")
        }
        .frame(minHeight: 28)
        .padding(.trailing, 10)
        .contentShape(Rectangle())
        .onTapGesture { collapsed.toggle() }
        .help(Project.home.path)
    }
}

private struct ProjectHeader: View {
    @Environment(AppStore.self) private var store
    let project: Project
    /// Rows the sidebar filter left, while it is active.
    var matches: Int? = nil
    @State private var hovering = false
    @State private var menuOpen = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: project.collapsed && matches == nil ? "chevron.right" : "chevron.down")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 12)
            // Colored letter badge: plain symbol tints get overridden in sidebar section headers.
            RoundedRectangle(cornerRadius: 5)
                .fill(project.color.color)
                .frame(width: 18, height: 18)
                .overlay {
                    Text(project.name.prefix(1).uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
            Text(project.name.uppercased())
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            Spacer()
            let open = store.ideas(in: project).filter { $0.state != .done }.count
            if open > 0 {
                Button { store.ideasProjectID = project.id } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "lightbulb").font(.system(size: 11, weight: .semibold))
                        Text("\(open)").font(Theme.Font.caption)
                    }
                    .foregroundStyle(Theme.secondaryText)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Ideas: \(open) open")
                .accessibilityLabel("Ideas")
            }
            let tasks = store.crons(in: project)
            if !tasks.isEmpty {
                let on = tasks.filter(\.enabled).count
                Button { store.cronsProjectID = project.id } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: 11, weight: .semibold))
                        Text("\(on)").font(Theme.Font.caption)
                    }
                    .foregroundStyle(on > 0 ? Theme.secondaryText : Theme.tertiaryText)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Scheduled tasks: \(on) on, \(tasks.count - on) off")
                .accessibilityLabel("Scheduled tasks")
            }
            let count = matches ?? store.sessions(in: project).count
            if count > 0 && !(hovering || menuOpen) {
                Text("\(count)")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.tertiaryText)
            }
            if hovering || menuOpen {
                PopoverMenuButton(width: 270, isOpen: $menuOpen) {
                    Image(systemName: "ellipsis")
                } content: {
                    ProjectMenu(project: project)
                }
                .buttonStyle(IconButtonStyle(size: 24))
                .help("Project options")
            }
            PopoverMenuButton(width: 280) {
                Image(systemName: "plus")
            } content: {
                MenuSectionLabel(title: "New session in \(project.name)")
                ForEach(store.presets) { preset in
                    MenuRow(title: "\(preset.label)", icon: preset.symbol,
                            subtitle: preset.command.isEmpty ? String(localized: "login shell") : preset.command) {
                        store.newSession(preset: preset, in: project)
                    }
                }
                if store.sandboxesAvailable {
                    MenuDivider()
                    SandboxPresetRows(project: project)
                }
                if store.gitProjects.contains(project.id) {
                    MenuDivider()
                    MenuRow(title: "New Session in Worktree…", icon: "arrow.triangle.branch") {
                        store.worktreeRequestProjectID = project.id
                    }
                }
            }
            .buttonStyle(IconButtonStyle(size: 24))
            .help("New session in \(project.name)")
        }
        .frame(minHeight: 28)
        .padding(.trailing, 10)
        .onHover { hovering = $0 }
        .contentShape(Rectangle())
        .onTapGesture { store.toggleCollapsed(project) }
        .help(project.path)
        .draggable("project:\(project.id.uuidString)") {
            Label(project.name, systemImage: "folder.fill")
                .padding(6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        }
        .contextMenu {
            if store.workspaces.count > 1 {
                Menu("Move to Workspace") {
                    ForEach(store.workspaces.filter { $0.id != project.workspaceID }) { ws in
                        Button { store.moveProject(project.id, to: ws.id) } label: {
                            Label(ws.name, systemImage: ws.symbol)
                        }
                    }
                }
            }
            Menu("Color") {
                ForEach(FolderColor.allCases, id: \.self) { c in
                    Button(c.rawValue.capitalized) { store.setColor(c, for: project) }
                }
            }
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: project.path)])
            }
            Button("Ideas…") { store.ideasProjectID = project.id }
            Button("Scheduled Tasks…") { store.cronsProjectID = project.id }
            if store.sandboxesAvailable {
                Button("Sandboxes…") { store.sandboxesProjectID = project.id }
            }
            Divider()
            Button("Remove Project", role: .destructive) { store.confirmRemoveProject(project) }
        }
    }
}

/// Clickable sidebar row: custom selection (white 10 % + workspace ring) and a hover "…" menu.
private struct SidebarSessionRow: View {
    @Environment(AppStore.self) private var store
    let session: Session
    let workspace: Workspace
    var isWorker = false
    @State private var hovering = false
    @State private var menuOpen = false

    private var selected: Bool { store.selectedSessionID == session.id }

    var body: some View {
        SessionRow(session: session, workers: isWorker ? [] : store.workers(of: session.id),
                   workersCollapsed: session.workersCollapsed == true) {
            store.toggleWorkersCollapsed(session.id)
        }
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .overlay(alignment: .trailing) {
                if hovering || menuOpen {
                    PopoverMenuButton(width: 250, isOpen: $menuOpen) {
                        Image(systemName: "ellipsis")
                    } content: {
                        SessionMenu(session: session)
                    }
                    .buttonStyle(IconButtonStyle(size: 26, filled: true))
                    .help("Session options")
                    .padding(.trailing, 6)
                }
            }
            .background(RoundedRectangle(cornerRadius: 9)
                .fill(Color.white.opacity(selected ? 0.10 : hovering ? 0.05 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 9)
                .strokeBorder(selected ? Theme.ring(workspace.color) : .clear, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .onHover { hovering = $0 }
            .onTapGesture { store.show(session.id) }
            .draggable("session:\(session.id.uuidString)") {
                Label(session.title, systemImage: session.symbol)
                    .font(Theme.Font.bodyMedium)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.elevated))
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(selected ? .isSelected : [])
            // Workers sit under the session that started them.
            .padding(.leading, isWorker ? 18 : 0)
    }
}

/// Session actions for the hover popover.
private struct SessionMenu: View {
    @Environment(AppStore.self) private var store
    let session: Session

    var body: some View {
        if session.archived {
            MenuRow(title: "Restore", icon: "arrow.uturn.backward") { store.show(session.id) }
        } else {
            MenuRow(title: "Rename…", icon: "pencil") { store.renamingSessionID = session.id }
            MenuRow(title: "Restart", icon: "arrow.clockwise") { store.confirmRestart(session.id) }
            if store.terminals.isRunning(session.id) {
                if session.status == .paused {
                    MenuRow(title: "Continue", icon: "play") { store.unpause(session.id) }
                } else {
                    MenuRow(title: "Pause", icon: "pause") { store.pause(session.id) }
                }
                MenuRow(title: "Stop", icon: "stop") { store.stop(session.id) }
            }
            // Pin and Clear Context.
            if session.pinned {
                MenuRow(title: "Unpin", icon: "pin.slash") { store.togglePinned(session.id) }
            } else {
                MenuRow(title: "Pin to Top", icon: "pin") { store.togglePinned(session.id) }
            }
            if store.offersClearContext(session) {
                MenuRow(title: "Clear Context", icon: "eraser") { store.confirmClearContext(session.id) }
                    .disabled(!store.canClearContext(session))
            }
            if session.resumeCommand != nil && !store.terminals.isRunning(session.id) {
                MenuRow(title: "Resume Conversation", icon: "arrow.uturn.forward") { store.resume(session.id) }
            }
            MenuRow(title: "Open in Split", icon: "rectangle.split.2x1") {
                store.split(.horizontal)
                store.show(session.id)
            }
            if store.canShowChanges(session) {
                MenuRow(title: "Show Changes…", icon: "plusminus") { store.changesSessionID = session.id }
            }
            if ClaudeMCP.isClaude(session.command) && session.sandbox == nil {
                MCPMenuSection(session: session)
            }
            if !store.workers(of: session.id).isEmpty {
                MenuDivider()
                MenuRow(title: "Show Swarm", icon: "square.grid.2x2") { store.showSwarm(session.id) }
                if !store.finishedWorkers(of: session.id).isEmpty {
                    MenuRow(title: "Remove Finished Workers…", icon: "checkmark.circle") {
                        confirmRemoveFinishedWorkers(of: session, store: store)
                    }
                }
            }
            MenuDivider()
            MenuRow(title: "Archive", icon: "archivebox", shortcut: "⇧⌘⌫") { store.confirmArchive(session.id) }
            if session.worktreePath != nil {
                MenuRow(title: "Remove Worktree…", icon: "arrow.triangle.branch", destructive: true) {
                    confirmRemoveWorktree()
                }
            }
        }
        MenuRow(title: "Delete", icon: "trash", destructive: true) { store.confirmDeleteSession(session.id) }
    }
}

/// The MCP servers Claude Code starts in the session's folder, with a switch each. Unfolds inside
/// the session menu: the list is read from disk only when asked for.
struct MCPMenuSection: View {
    @Environment(AppStore.self) private var store
    let session: Session
    @State private var open: Bool
    @State private var servers: [ClaudeMCP.Server]?
    @State private var changed: Bool
    @State private var failure: String?

    /// `preview` shows the section unfolded with made-up servers (snapshot mode).
    init(session: Session, preview: [ClaudeMCP.Server]? = nil) {
        self.session = session
        _open = State(initialValue: preview != nil)
        _servers = State(initialValue: preview)
        _changed = State(initialValue: preview != nil)
    }

    var body: some View {
        MenuRow(title: "MCP Servers", icon: "puzzlepiece.extension",
                trailingIcon: open ? "chevron.down" : "chevron.right", dismisses: false) {
            open.toggle()
            if open { load() }
        }
        if open {
            if let servers {
                if servers.isEmpty {
                    note("No MCP servers in this folder.")
                }
                ForEach(servers) { server in
                    MenuRow(title: LocalizedStringKey(server.label), icon: server.enabled ? "checkmark.circle.fill" : "circle",
                            subtitle: sourceName(server.source), dismisses: false) {
                        toggle(server)
                    }
                    .accessibilityValue(server.enabled ? Text("On") : Text("Off"))
                }
            }
            if let failure {
                Text(failure).font(Theme.Font.caption).foregroundStyle(Color(hex: 0xFF6B6B))
                    .padding(.horizontal, 10).padding(.vertical, 4)
            }
            if changed {
                if store.terminals.isRunning(session.id) {
                    note("Applies when the session restarts.")
                    MenuRow(title: "Restart to Apply", icon: "arrow.clockwise") { store.confirmReload(session.id) }
                } else {
                    note("Applies the next time the session starts.")
                }
            }
            MenuDivider()
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(Theme.Font.caption).foregroundStyle(Theme.tertiaryText)
            .padding(.horizontal, 10).padding(.vertical, 4)
    }

    private func sourceName(_ source: ClaudeMCP.Source) -> String {
        switch source {
        case .user: return String(localized: "All projects")
        case .local: return String(localized: "This project")
        case .project: return ".mcp.json"
        case .plugin(let name): return String(localized: "Plugin \(name)")
        }
    }

    private func load() {
        guard let dir = store.workingDirectory(for: session) else { return }
        Task.detached {
            ClaudeMCP.applyDefaults(for: dir)
            let found = ClaudeMCP.servers(for: dir)
            await MainActor.run { servers = found }
        }
    }

    private func toggle(_ server: ClaudeMCP.Server) {
        guard let dir = store.workingDirectory(for: session) else { return }
        let enable = !server.enabled
        Task.detached {
            let message: String?
            do {
                try ClaudeMCP.setEnabled(server.name, enable, for: dir)
                message = nil
            } catch ClaudeMCP.Failure.busy {
                message = String(localized: "Claude Code is using its settings file. Try again.")
            } catch {
                message = String(localized: "Claude Code's settings file could not be read.")
            }
            let found = ClaudeMCP.servers(for: dir)
            await MainActor.run {
                servers = found
                failure = message
                if message == nil { changed = true }
            }
        }
    }
}

extension SessionMenu {
    fileprivate func confirmRemoveWorktree() {
        guard let path = session.worktreePath else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Remove worktree “\(session.branch ?? "")”?")
        alert.informativeText = String(localized: "Stops the session and deletes \(path). The branch is kept. Uncommitted changes block the removal.")
        alert.addButton(withTitle: String(localized: "Remove"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let id = session.id
        Task { @MainActor in
            do {
                try await store.removeWorktree(of: id)
            } catch {
                let fail = NSAlert()
                fail.messageText = String(localized: "Could not remove the worktree")
                fail.informativeText = error.localizedDescription
                fail.runModal()
            }
        }
    }
}

@MainActor
private func confirmRemoveFinishedWorkers(of session: Session, store: AppStore) {
    let count = store.finishedWorkers(of: session.id).count
    let alert = NSAlert()
    alert.messageText = String(localized: "Remove the finished workers of “\(session.title)”?")
    alert.informativeText = String(localized: "Deletes \(count) sessions that are ready or have exited, and their worktrees. Branches are kept. A worktree with uncommitted changes stays, with its session.")
    alert.addButton(withTitle: String(localized: "Remove"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let id = session.id
    Task { @MainActor in
        let kept = await store.removeFinishedWorkers(of: id)
        guard kept > 0 else { return }
        let note = NSAlert()
        note.messageText = String(localized: "\(kept) workers were kept")
        note.informativeText = String(localized: "Their worktrees have uncommitted changes.")
        note.runModal()
    }
}

/// Project actions for the hover popover.
private struct ProjectMenu: View {
    @Environment(AppStore.self) private var store
    let project: Project

    var body: some View {
        let others = store.workspaces.filter { $0.id != project.workspaceID }
        if !others.isEmpty {
            MenuSectionLabel(title: "Move to workspace")
            ForEach(others) { ws in
                MenuRow(title: "\(ws.name)", icon: ws.symbol) { store.moveProject(project.id, to: ws.id) }
            }
            MenuDivider()
        }
        MenuSectionLabel(title: "Color")
        ColorSwatchRow(selected: project.color) { store.setColor($0, for: project) }
        MenuDivider()
        MenuRow(title: "Reveal in Finder", icon: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: project.path)])
        }
        MenuRow(title: "Ideas…", icon: "lightbulb") { store.ideasProjectID = project.id }
        MenuRow(title: "Scheduled Tasks…", icon: "clock.arrow.circlepath") { store.cronsProjectID = project.id }
        if store.sandboxesAvailable {
            MenuRow(title: "Sandboxes…", icon: "shippingbox") { store.sandboxesProjectID = project.id }
        }
        MenuRow(title: "Remove Project", icon: "minus.circle", destructive: true) { store.confirmRemoveProject(project) }
    }
}

/// Session row: status-tinted icon tile, title, status line with age, unread/attention dot.
struct SessionRow: View {
    let session: Session
    /// Sessions this one started: summarized under its status, with a toggle to hide their rows.
    var workers: [Session] = []
    var workersCollapsed = false
    var toggleWorkers: () -> Void = {}

    private var dimmed: Bool { session.status == .exited }

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8)
                .fill(session.status.tile)
                .frame(width: 28, height: 28)
                .overlay {
                    Image(systemName: session.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(session.status.dot)
                }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(session.title)
                        .font(.system(size: 13, weight: session.unread || session.status == .needsInput ? .semibold : .medium))
                        .foregroundStyle(Theme.text.opacity(dimmed ? 0.7 : 1))
                        .lineLimit(1)
                    if let sandbox = session.sandbox {
                        SandboxBadge(name: sandbox, compact: true)
                    }
                }
                if let branch = session.branch {
                    Label(branch, systemImage: "arrow.triangle.branch")
                        .labelStyle(BranchLabelStyle())
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(statusLine)
                        .font(Theme.Font.caption)
                        .foregroundStyle(session.status.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(Text(verbatim: statusLine))
                }
                if !workers.isEmpty {
                    Button(action: toggleWorkers) {
                        HStack(spacing: 4) {
                            Image(systemName: workersCollapsed ? "chevron.right" : "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Theme.tertiaryText)
                            workersSummary
                                .font(Theme.Font.caption)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(workersCollapsed ? LocalizedStringKey("Show workers") : LocalizedStringKey("Hide workers"))
                }
            }
            Spacer(minLength: 4)
            if session.pinned {
                Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Theme.tertiaryText)
                    .help("Pinned")
                    .accessibilityLabel("Pinned")
            }
            if session.status == .needsInput {
                Circle().fill(session.status.dot)
                    .frame(width: 8, height: 8)
                    .background(Circle().fill(session.status.dot.opacity(0.18)).frame(width: 14, height: 14))
            } else if session.status == .working {
                StatusDot(status: .working)
            } else if session.unread {
                Circle().fill(Theme.text).frame(width: 7, height: 7)
            }
        }
        .padding(.vertical, 3)
    }

    /// "Needs input 1 · Working 3": what needs you first, each count in its status color.
    private var workersSummary: Text {
        let order: [SessionStatus] = [.needsInput, .working, .starting, .idle, .paused, .exited]
        let parts = order.compactMap { status -> Text? in
            let n = workers.filter { $0.status == status }.count
            return n == 0 ? nil : Text(verbatim: "\(status.label) \(n)").foregroundStyle(status.text)
        }
        return parts.dropFirst().reduce(parts[0]) { $0 + Text(verbatim: " · ").foregroundStyle(Theme.tertiaryText) + $1 }
    }

    private var statusLine: String {
        switch session.status {
        case .exited:
            if let code = session.exitCode { return String(localized: "Exited (\(code))") }
            return session.status.label
        case .starting:
            return String(localized: "Starting…")
        case .working where session.activity != nil:
            // What it is doing says more than how long: one line, so the row keeps its height.
            return "\(session.status.label) · \(session.activity!)"
        default:
            return "\(session.status.label) · \(Self.age(session.statusChangedAt))"
        }
    }

    /// "now", "4 min", "2 h"… in the app's language (not the system's, which may differ).
    static func age(_ date: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 60 { return String(localized: "now") }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 1
        formatter.allowedUnits = [.minute, .hour, .day]
        var calendar = Calendar.current
        calendar.locale = AppLanguage.locale
        formatter.calendar = calendar
        return formatter.string(from: seconds) ?? ""
    }
}

/// Tight icon + text for branch names.
struct BranchLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 10, weight: .semibold))
            configuration.title
        }
    }
}

/// The pulse runs as a Core Animation layer animation: a SwiftUI `repeatForever` re-lays out
/// the whole window every frame and pins the main thread at ~100% CPU.
struct StatusDot: View {
    let status: SessionStatus

    var body: some View {
        PulsingDot(color: NSColor(status.tint), pulsing: status == .working)
            .frame(width: 8, height: 8)
    }
}

private struct PulsingDot: NSViewRepresentable {
    let color: NSColor
    let pulsing: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 4
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let layer = view.layer else { return }
        layer.backgroundColor = color.cgColor
        let running = layer.animation(forKey: "pulse") != nil
        if pulsing && !running {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.35
            pulse.duration = 0.7
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            pulse.isRemovedOnCompletion = false
            layer.add(pulse, forKey: "pulse")
        } else if !pulsing && running {
            layer.removeAnimation(forKey: "pulse")
        }
    }
}

/// "+" rows that start an agent in a new Docker sandbox; only shown when sbx is installed.
struct SandboxPresetRows: View {
    @Environment(AppStore.self) private var store
    let project: Project

    var body: some View {
        MenuRow(title: "Claude in a Sandbox", icon: "shippingbox", subtitle: "sbx run claude") {
            store.newSandboxSession(agent: "claude", in: project)
        }
        MenuRow(title: "Codex in a Sandbox", icon: "shippingbox", subtitle: "sbx run codex") {
            store.newSandboxSession(agent: "codex", in: project)
        }
    }
}

/// Marks a session whose agent runs in a Docker sandbox. Compact in sidebar rows: no taller than the title.
struct SandboxBadge: View {
    let name: String
    var compact = false

    var body: some View {
        Label("sandbox", systemImage: "shippingbox")
            .labelStyle(BranchLabelStyle())
            .font(Theme.Font.caption)
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, compact ? 4 : 6)
            .padding(.vertical, compact ? 0 : 2)
            .background(RoundedRectangle(cornerRadius: compact ? 4 : 5).fill(Color.white.opacity(0.06)))
            .help("Runs in the Docker sandbox \(name)")
            .accessibilityLabel("Sandbox \(name)")
    }
}
