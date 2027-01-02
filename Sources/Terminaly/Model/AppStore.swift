import AppKit
import Foundation
import Observation
import SwiftUI
import TerminalyKit

@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    var workspaces: [Workspace] = []
    var selectedWorkspaceID: UUID?
    var projects: [Project] = []
    var sessions: [Session] = []
    var presets: [Preset] = Preset.defaults
    var layout: PaneNode = .empty()
    var focusedLeafID: UUID?
    var selectedSessionID: UUID?
    var showPalette = false
    var renamingSessionID: UUID?
    var renamingWorkspaceID: UUID?
    /// Pane shown alone (⌘↩); runtime only.
    var zoomedLeafID: UUID?
    /// Projects that are git repositories (worktree sessions are offered for these).
    var gitProjects: Set<UUID> = []
    /// Project whose "New Session in Worktree" sheet is open.
    var worktreeRequestProjectID: UUID?
    /// Session whose "Show Changes" sheet is open.
    var changesSessionID: UUID?
    /// Project whose "Sandboxes" sheet is open.
    var sandboxesProjectID: UUID?
    /// `sbx` is installed: sandbox sessions are offered. Cached (it looks at the filesystem), checked at
    /// launch and whenever the app becomes active.
    private(set) var sandboxesAvailable = false
    /// Scheduled tasks of every project, as the session host last sent them.
    var crons: [CronJob] = []
    /// Project whose "Scheduled Tasks" sheet is open.
    var cronsProjectID: UUID?
    /// The running host predates scheduled tasks.
    var cronsUnsupported = false
    /// Why the host refused the last change to a scheduled task.
    var cronError: String?
    /// Ideas of every project, as the session host last sent them.
    var ideas: [Idea] = []
    /// Project whose "Ideas" sheet is open.
    var ideasProjectID: UUID?
    /// The running host predates ideas.
    var ideasUnsupported = false
    /// Why the host refused the last change to an idea.
    var ideaError: String?
    /// Sandbox sessions waiting for sbx to say whether their sandbox still exists.
    @ObservationIgnored private var reopening: Set<UUID> = []
    /// Layout each workspace had before Show Swarm replaced it; runtime only.
    var layoutsBeforeSwarm: [UUID: PaneNode] = [:]
    /// Times a request ran out against a hung host; the self-test reads it instead of an alert.
    private(set) var hostTimeouts = 0
    @ObservationIgnored private var hostAlertShown = false

    @ObservationIgnored let terminals = TerminalRegistry()
    @ObservationIgnored let resources = ResourceMonitor()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored var webChangesSource: DispatchSourceFileSystemObject?

    private init() {
        load()
        if workspaces.isEmpty {  // fresh install: no state file yet
            let ws = Workspace(name: "Personal", symbol: "house.fill")
            workspaces = [ws]
            selectedWorkspaceID = ws.id
        }
        terminals.store = self
        resources.client = terminals.client
        refreshGitProjects()
        refreshSandboxAvailability()
    }

    func refreshSandboxAvailability(completion: (() -> Void)? = nil) {
        Task {
            let available = await Task.detached { Sandbox.available }.value
            if self.sandboxesAvailable != available { self.sandboxesAvailable = available }
            completion?()
        }
    }

    func refreshGitProjects() {
        let candidates = projects.map { ($0.id, $0.path) }
        Task {
            var found: Set<UUID> = []
            for (id, path) in candidates where await Git.isRepository(path) { found.insert(id) }
            self.gitProjects = found
        }
    }

    /// Where a session's shell starts: its worktree, else its project folder.
    func workingDirectory(for s: Session) -> String? {
        s.worktreePath ?? project(s.projectID)?.path
    }

    /// Reconnects to the session host: re-attaches surviving sessions and adopts ones
    /// created elsewhere (e.g. `tly new`).
    func connectToHost(completion: (() -> Void)? = nil) {
        terminals.connect { [weak self] infos in
            guard let self else { return }
            // Before adopting: a session started from the page in a project added there belongs to it.
            self.applyWebChanges()
            self.watchWebChanges()
            for info in infos where info.running { self.adopt(info) }
            self.scheduleSave()
            self.refreshCrons()
            self.refreshIdeas()
            completion?()
        }
    }

    /// A running host session this store doesn't know (started with `tly new` or from the web) becomes
    /// a session of the project with that folder, named after the matching preset.
    func adopt(_ info: SessionInfo) {
        if let i = sessions.firstIndex(where: { $0.id == info.id }) {
            // Started elsewhere (the web, `tly`) into a sandbox the app did not know it had: an older
            // `sbx run claude` session that found its sandbox.
            if sessions[i].sandbox == nil, let box = info.sandbox {
                sessions[i].sandbox = box
                scheduleSave()
            }
            return
        }
        let project = adoptionProject(for: info)
        let preset = presets.first { $0.command == info.command }
        let n = sessions.filter { $0.projectID == project.id && $0.command == info.command }.count + 1
        // A sandbox session's command ends with its agent (`sbx run --name NAME claude`) or its name (reopen).
        let agent = info.sandbox == nil ? nil : info.command.split(separator: " ").last.map(String.init).flatMap { Sandbox.agents.contains($0) ? $0 : nil }
        let label = preset?.label ?? agent.map { $0.prefix(1).uppercased() + $0.dropFirst() }
            ?? (info.sandbox ?? (info.command.isEmpty ? "Shell" : info.command))
        var s = Session(id: info.id, projectID: project.id,
                        title: info.title ?? (n > 1 ? "\(label) \(n)" : label),
                        command: info.command,
                        symbol: preset?.symbol ?? (info.sandbox != nil ? "shippingbox" : "terminal"),
                        createdAt: info.createdAt)
        s.userTitled = info.title != nil
        s.parentID = info.parent
        s.sandbox = info.sandbox
        // Not in the project folder: a worktree (its own, or the one of the session that started it).
        if info.cwd != project.path {
            s.worktreePath = info.cwd
            s.branch = info.branch ?? sessions.first { $0.worktreePath == info.cwd }?.branch
        }
        sessions.append(s)
        scheduleSave()
    }

    /// A worktree folder is not a project: the session belongs to the repository's project,
    /// which the host names, or which a known session in that folder shows.
    private func adoptionProject(for info: SessionInfo) -> Project {
        if let p = projects.first(where: { $0.path == info.cwd }) { return p }
        if let path = info.projectPath { return addProject(at: URL(fileURLWithPath: path)) }
        if let s = sessions.first(where: { $0.worktreePath == info.cwd }), let p = project(s.projectID) { return p }
        if info.cwd == Project.home.path { return .home }
        return addProject(at: URL(fileURLWithPath: info.cwd))
    }

    // MARK: Lookup

    func session(_ id: UUID?) -> Session? {
        guard let id else { return nil }
        return sessions.first { $0.id == id }
    }

    func project(_ id: UUID?) -> Project? {
        guard let id else { return nil }
        return id == Project.home.id ? .home : projects.first { $0.id == id }
    }

    func sessions(in project: Project, archived: Bool = false) -> [Session] {
        sessions
            .filter { $0.projectID == project.id && $0.archived == archived }
            .sorted(by: SessionOrder.precedes)
    }

    var currentWorkspace: Workspace? { workspaces.first { $0.id == selectedWorkspaceID } }

    /// Color of the selected workspace; drives focus rings, selection and primary buttons.
    var accent: FolderColor { currentWorkspace?.color ?? .blue }

    /// Projects of the selected workspace, in sidebar order.
    var visibleProjects: [Project] { projects.filter { $0.workspaceID == selectedWorkspaceID } }

    func projects(in workspace: Workspace) -> [Project] {
        projects.filter { $0.workspaceID == workspace.id }
    }

    func workspace(of sessionID: UUID) -> Workspace? {
        guard let wid = project(session(sessionID)?.projectID)?.workspaceID else { return nil }
        return workspaces.first { $0.id == wid }
    }

    /// Sessions in a workspace waiting for the user; drives the badge on its pill.
    func attentionCount(in workspace: Workspace) -> Int {
        let ids = Set(projects(in: workspace).map(\.id))
        return sessions.filter { ids.contains($0.projectID) && !$0.archived && $0.status == .needsInput }.count
    }

    var archivedSessions: [Session] {
        let ids = Set((visibleProjects + [.home]).map(\.id))
        return sessions.filter { $0.archived && ids.contains($0.projectID) }
    }

    /// Project new sessions go to by default: the focused session's project, else the first visible one.
    var currentProject: Project? {
        if let p = project(session(selectedSessionID)?.projectID), p.workspaceID == selectedWorkspaceID { return p }
        return visibleProjects.first
    }

    private func update(_ id: UUID, _ change: (inout Session) -> Void) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        change(&sessions[i])
    }

    // MARK: Projects

    func addProjectWithPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Add Project")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { addProject(at: url) }
    }

    /// Asks for a name and location, creates the folder and adds it as a project.
    func newProjectWithPanel() {
        let panel = NSSavePanel()
        panel.title = String(localized: "New Project")
        panel.prompt = String(localized: "Create")
        panel.nameFieldLabel = String(localized: "Folder Name:")
        panel.nameFieldStringValue = String(localized: "New Project")
        panel.canCreateDirectories = true
        panel.directoryURL = projects.last.map { URL(fileURLWithPath: $0.path).deletingLastPathComponent() }
        let gitKey = "newProjectGitInit"
        let gitBox = NSButton(checkboxWithTitle: String(localized: "Initialize Git repository"), target: nil, action: nil)
        gitBox.state = UserDefaults.standard.object(forKey: gitKey) as? Bool ?? true ? .on : .off
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: gitBox.fittingSize.width + 40, height: gitBox.fittingSize.height + 16))
        gitBox.frame.origin = NSPoint(x: 20, y: 8)
        accessory.addSubview(gitBox)
        panel.accessoryView = accessory
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let gitInit = gitBox.state == .on
        UserDefaults.standard.set(gitInit, forKey: gitKey)
        do {
            // The save panel already confirmed replacing an existing item; an existing folder is just reused.
            var isDir: ObjCBool = false
            if !FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) || !isDir.boolValue {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            }
            addProject(at: url)
            guard gitInit else { return }
            Task {
                guard await !Git.isRepository(url.path) else { return }
                do {
                    _ = try await Git.run(["init"], in: url.path)
                    refreshGitProjects()
                } catch {
                    NSAlert(error: error).runModal()
                }
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @discardableResult
    func addProject(at url: URL) -> Project {
        if let existing = projects.first(where: { $0.path == url.path }) { return existing }
        let color = FolderColor.allCases[projects.count % FolderColor.allCases.count]
        let p = Project(name: url.lastPathComponent, path: url.path, color: color,
                        workspaceID: selectedWorkspaceID ?? workspaces.first?.id)
        projects.append(p)
        scheduleSave()
        refreshGitProjects()
        return p
    }

    func removeProject(_ project: Project) {
        for s in sessions where s.projectID == project.id { deleteSession(s.id) }
        projects.removeAll { $0.id == project.id }
        scheduleSave()
    }

    func setColor(_ color: FolderColor, for project: Project) {
        guard let i = projects.firstIndex(where: { $0.id == project.id }) else { return }
        projects[i].color = color
        scheduleSave()
    }

    func toggleCollapsed(_ project: Project) {
        guard let i = projects.firstIndex(where: { $0.id == project.id }) else { return }
        projects[i].collapsed.toggle()
        scheduleSave()
    }

    // MARK: Sessions

    @discardableResult
    func newSession(preset: Preset, in project: Project? = nil, worktreePath: String? = nil, branch: String? = nil) -> Session? {
        guard let project = project ?? currentProject else {
            addProjectWithPanel()
            guard let p = visibleProjects.first else { return nil }
            return newSession(preset: preset, in: p)
        }
        let n = sessions.filter { $0.projectID == project.id && $0.command == preset.command }.count + 1
        var s = Session(projectID: project.id,
                        title: n > 1 ? "\(preset.label) \(n)" : preset.label,
                        command: preset.command,
                        symbol: preset.symbol)
        s.worktreePath = worktreePath
        s.branch = branch
        sessions.append(s)
        terminals.start(s, cwd: worktreePath ?? project.path)
        show(s.id)
        scheduleSave()
        return s
    }

    /// A shell in the user's home folder, in no project.
    func newHomeShell() {
        newSession(preset: Preset(label: "Shell", command: "", symbol: "terminal"), in: .home)
    }

    /// Shows a session: focuses its pane if visible, otherwise puts it in the focused pane.
    func show(_ id: UUID) {
        guard let s = session(id) else { return }
        if s.archived {
            // Its workers were archived with it.
            for w in sessions where w.parentID == id && w.projectID == s.projectID && w.archived {
                update(w.id) { $0.archived = false }
            }
            update(id) { $0.archived = false }
        }
        if let ws = workspace(of: id), ws.id != selectedWorkspaceID { selectWorkspace(ws.id) }
        if let leaf = layout.leaf(showing: id) {
            focusedLeafID = leaf
        } else {
            let target = focusedLeafID.flatMap { layout.leafIDs.contains($0) ? $0 : nil } ?? layout.leafIDs.first!
            layout = layout.mapLeaf(target) { _ in .leaf(id: target, sessionID: id) }
            focusedLeafID = target
        }
        selectedSessionID = id
        update(id) { $0.unread = false }
        terminals.focus(id)
        scheduleSave()
    }

    func restart(_ id: UUID) {
        guard launch(id) else { return }
        resumeWorkers(of: id)
        show(id)
    }

    /// Restarts the session continuing the agent's previous conversation (`claude --resume <id>`).
    func resume(_ id: UUID) {
        guard let command = session(id)?.resumeCommand, launch(id, command: command) else { return }
        resumeWorkers(of: id)
        show(id)
    }

    private func launch(_ id: UUID, command: String? = nil) -> Bool {
        guard let s = session(id), let cwd = workingDirectory(for: s), !reopening.contains(id) else { return false }
        terminals.stop(id)
        update(id) { $0.status = .starting; $0.exitCode = nil; $0.permissionPending = false }
        if s.isSandboxed {
            reopenSandbox(s, cwd: cwd)
            return true
        }
        // Before the agent reads its settings. Short wait: this is the main thread.
        if ClaudeMCP.isClaude(command ?? s.command) { ClaudeMCP.applyDefaults(for: cwd, wait: 0.3) }
        terminals.start(s, cwd: cwd, command: command)
        return true
    }

    /// A sandbox session goes back into its sandbox: never `claude --resume`, never its creation command
    /// (that would make another sandbox). sbx is asked first, off the main thread, whether the sandbox is
    /// still there; a session from before sandboxes were tracked learns its name here.
    private func reopenSandbox(_ s: Session, cwd: String) {
        let id = s.id, sandbox = s.sandbox, command = s.command, tly = DaemonClient.tlyPath
        let taken = Set(sessions.filter { $0.id != id }.compactMap(\.sandbox))
        reopening.insert(id)
        Task {
            let result = await Task.detached {
                Result { () throws -> (name: String?, bridge: String?) in
                    (try Sandbox.reopenName(sandbox: sandbox, command: command, folder: cwd, taken: taken),
                     Sandbox.bridgeLoader(tlyPath: tly))
                }
            }.value
            self.reopening.remove(id)
            // Deleted, or started some other way, while sbx was asked.
            guard var current = self.session(id), !self.terminals.isRunning(id) else { return }
            switch result {
            case .failure(let error):
                self.terminals.failStart(id, message: error.localizedDescription)
            case .success(let found):
                if let name = found.name, current.sandbox == nil {
                    self.update(id) { $0.sandbox = name }
                    current.sandbox = name
                    self.scheduleSave()
                }
                // An old session whose sandbox cannot be told apart keeps its own command.
                let reopen = found.name.map { Sandbox.reopenCommand(name: $0, bridgeTly: found.bridge) }
                self.terminals.start(current, cwd: cwd, command: reopen ?? current.command)
            }
        }
    }

    /// Starting a session brings back its stopped workers, each continuing its own conversation.
    /// A worker with no saved conversation stays stopped: its command alone would not repeat its brief.
    private func resumeWorkers(of id: UUID) {
        for w in workers(of: id) where !terminals.isRunning(w.id) {
            guard w.canContinue else { continue }
            _ = launch(w.id, command: w.resumeCommand)
        }
    }

    /// Stops the session's processes without killing them: no CPU until `unpause`.
    func pause(_ id: UUID) {
        guard let s = session(id), s.status != .paused else { return }
        terminals.setPaused(id, true)
    }

    func unpause(_ id: UUID) {
        guard session(id)?.status == .paused else { return }
        terminals.setPaused(id, false)
    }

    /// Ends the process (frees its memory) but keeps the session, so it can be restarted or resumed.
    /// Its workers stop with it.
    func stop(_ id: UUID) {
        for sid in [id] + workers(of: id).map(\.id) {
            terminals.stop(sid)
            update(sid) { $0.status = .exited; $0.permissionPending = false }
        }
    }

    /// Answers the agent's permission dialog: Enter accepts the highlighted "Yes", Esc declines.
    func respondToPermission(_ id: UUID, allow: Bool) {
        guard let s = session(id), s.permissionPending, terminals.isRunning(id) else { return }
        terminals.client.sendInput(id, Array((allow ? "\r" : "\u{1b}").utf8)[...])
        update(id) {
            $0.permissionPending = false
            $0.attentionDetail = nil
            $0.status = allow ? .working : .idle
            $0.statusChangedAt = Date()
        }
        Notifier.clear(sessionID: id)
        Notifier.updateBadge(count: sessions.filter { $0.status == .needsInput }.count)
    }

    /// Its workers are archived with it.
    func archive(_ id: UUID) {
        for sid in [id] + workers(of: id).map(\.id) {
            terminals.stop(sid)
            clearFromLayouts(sid)
            update(sid) { $0.archived = true; $0.status = .exited }
            if selectedSessionID == sid { selectedSessionID = nil }
        }
        scheduleSave()
    }

    func deleteSession(_ id: UUID) {
        terminals.stop(id)
        clearFromLayouts(id)
        sessions.removeAll { $0.id == id }
        if selectedSessionID == id { selectedSessionID = nil }
        scheduleSave()
    }

    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        update(id) { $0.title = t; $0.userTitled = true }
        scheduleSave()
    }

    func togglePinned(_ id: UUID) {
        update(id) { $0.pinned.toggle() }
        scheduleSave()
    }

    /// Selects the next/previous visible session in sidebar order.
    func cycleSession(by offset: Int) {
        let order = (visibleProjects + [.home]).flatMap { sidebarSessions(in: $0) }.map(\.session.id)
        guard !order.isEmpty else { return }
        let i = selectedSessionID.flatMap { order.firstIndex(of: $0) } ?? -offset
        show(order[(i + offset + order.count) % order.count])
    }

    /// Every non-archived session in sidebar order across all workspaces. Workers of a collapsed
    /// parent are included: a folded worker waiting for input must still be reachable.
    private var allSessionsInSidebarOrder: [Session] {
        (workspaces.flatMap { projects(in: $0) } + [.home]).flatMap { p in
            sidebarSessions(in: p).flatMap { entry in
                [entry.session] + (entry.session.workersCollapsed == true ? workers(of: entry.session.id) : [])
            }
        }
        .filter { !$0.archived }
    }

    var hasSessionNeedingInput: Bool {
        sessions.contains { !$0.archived && $0.status == .needsInput }
    }

    /// Shows the next session waiting for the user after the selected one, wrapping around
    /// and switching workspace if needed. The selected one comes last, so a lone match is re-shown.
    func focusNextAttention() {
        let order = allSessionsInSidebarOrder
        let start = selectedSessionID.flatMap { id in order.firstIndex { $0.id == id } } ?? -1
        let next = order.indices.lazy
            .map { order[(start + 1 + $0) % order.count] }
            .first { $0.status == .needsInput }
        guard let next else { return NSSound.beep() }
        show(next.id)
    }

    // MARK: Panes

    func focus(leaf: UUID) {
        focusedLeafID = leaf
        if let sid = layout.sessionID(inLeaf: leaf) {
            selectedSessionID = sid
            update(sid) { $0.unread = false }
        }
    }

    func split(_ axis: SplitAxis, leaf: UUID? = nil) {
        guard let target = leaf ?? focusedLeafID ?? layout.leafIDs.first else { return }
        let newLeaf = PaneNode.empty()
        layout = layout.mapLeaf(target) { old in
            .split(id: UUID(), axis: axis, children: [old, newLeaf])
        }
        focusedLeafID = newLeaf.id
        scheduleSave()
    }

    func toggleZoom(_ leaf: UUID? = nil) {
        if zoomedLeafID != nil {
            zoomedLeafID = nil
        } else if layout.leafIDs.count > 1, let target = leaf ?? focusedLeafID {
            zoomedLeafID = target
            focus(leaf: target)
        }
    }

    /// Drops a session onto a pane: `edge` nil replaces the pane's session, otherwise the pane
    /// splits and the session opens on that side.
    func place(_ sessionID: UUID, in leaf: UUID, edge: Edge?) {
        guard session(sessionID) != nil, layout.leafIDs.contains(leaf) else { return }
        if edge == nil && layout.sessionID(inLeaf: leaf) == sessionID { return }
        layout = layout.clearing(sessionID)
        zoomedLeafID = nil
        if let edge {
            let fresh = PaneNode.leaf(id: UUID(), sessionID: sessionID)
            let axis: SplitAxis = (edge == .leading || edge == .trailing) ? .horizontal : .vertical
            let first = edge == .leading || edge == .top
            layout = layout.mapLeaf(leaf) { old in
                .split(id: UUID(), axis: axis, children: first ? [fresh, old] : [old, fresh])
            }
            focusedLeafID = fresh.id
        } else {
            layout = layout.mapLeaf(leaf) { _ in .leaf(id: leaf, sessionID: sessionID) }
            focusedLeafID = leaf
        }
        selectedSessionID = sessionID
        update(sessionID) { $0.unread = false }
        terminals.focus(sessionID)
        scheduleSave()
    }

    func closePane(_ leaf: UUID? = nil) {
        guard let target = leaf ?? focusedLeafID else { return }
        layout = layout.removing(target) ?? .empty()
        if zoomedLeafID == target || layout.leafIDs.count < 2 { zoomedLeafID = nil }
        focusedLeafID = layout.leafIDs.first
        if let f = focusedLeafID { focus(leaf: f) }
        scheduleSave()
    }

    // MARK: Status (called by terminals and hook server)

    func terminalTitleChanged(_ id: UUID, title: String) {
        guard let s = session(id), !s.userTitled, !title.isEmpty, s.title != title else { return }
        update(id) { $0.title = String(title.prefix(60)) }
    }

    func outputReceived(_ id: UUID) {
        guard selectedSessionID != id, let s = session(id), !s.unread else { return }
        update(id) { $0.unread = true }
    }

    /// Status reported by the session host (hooks or output activity).
    func applyStatus(_ id: UUID, status raw: String, detail: String?, notify: Bool, exitCode: Int32?,
                     permission: Bool = false, agentSessionID: String? = nil) {
        guard let old = session(id), let status = SessionStatus(rawValue: raw) else { return }
        update(id) {
            if $0.status != status { $0.statusChangedAt = Date() }
            $0.status = status
            if status == .exited { $0.exitCode = exitCode }
            $0.permissionPending = status == .needsInput && permission
            $0.attentionDetail = status == .needsInput ? detail : nil
            $0.activity = status == .working ? detail : nil
            if let agentSessionID { $0.agentSessionID = agentSessionID }
        }
        if agentSessionID != nil && agentSessionID != old.agentSessionID { scheduleSave() }
        if notify && !(NSApp.isActive && selectedSessionID == id) {
            update(id) { $0.unread = true }
            Notifier.post(session: old, project: project(old.projectID), status: status, detail: detail,
                          permission: status == .needsInput && permission)
        }
        Notifier.updateBadge(count: sessions.filter { $0.status == .needsInput }.count)
    }

    // MARK: Persistence

    private static var stateURL: URL {
        let dir = ProcessInfo.processInfo.environment["TERMINALY_STATE_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Terminaly", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.stateURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else { return }
        projects = state.projects
        workspaces = state.workspaces ?? []
        if workspaces.isEmpty {
            workspaces = [Workspace(name: "Personal", layout: state.layout)]
        }
        // Projects from older files (or pointing at a deleted workspace) go to the first workspace.
        let known = Set(workspaces.map(\.id))
        for i in projects.indices where projects[i].workspaceID.map({ !known.contains($0) }) ?? true {
            projects[i].workspaceID = workspaces[0].id
        }
        selectedWorkspaceID = state.selectedWorkspaceID.flatMap { known.contains($0) ? $0 : nil } ?? workspaces[0].id
        sessions = state.sessions.map { s in
            var s = s
            s.status = .exited  // corrected by connectToHost() for sessions still alive in the host
            return s
        }
        presets = state.presets.isEmpty ? Preset.defaults : state.presets
        layout = currentWorkspace?.layout ?? .empty()
        focusedLeafID = layout.leafIDs.first
        selectedSessionID = state.selectedSessionID
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        commitLayout()
        let state = PersistedState(projects: projects, sessions: sessions, presets: presets,
                                   layout: layout, selectedSessionID: selectedSessionID,
                                   workspaces: workspaces, selectedWorkspaceID: selectedWorkspaceID)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(state) {
            try? data.write(to: Self.stateURL, options: .atomic)
        }
    }
}

extension AppStore {
    func confirmStopAll() {
        let live = sessions.filter { terminals.isRunning($0.id) }
        guard !live.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Stop all sessions?")
        alert.informativeText = String(localized: "Running sessions that will be terminated: \(live.count).")
        alert.addButton(withTitle: String(localized: "Stop All"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        for s in live {
            terminals.stop(s.id)
            update(s.id) { $0.status = .exited }
        }
    }

    /// Replaces the session host (`tly daemon`), e.g. one left running by an older version of the app.
    /// Every session ends with it; the agents that have a saved conversation continue it in the new host.
    func restartHost(completion: ((_ resumed: Int) -> Void)? = nil) {
        let live = sessions.filter { terminals.isRunning($0.id) }.map(\.id)
        terminals.restartHost { [weak self] infos in
            guard let self else { return }
            for info in infos where info.running { self.adopt(info) }
            var resumed = 0
            if self.terminals.client.isConnected {
                for id in live {
                    guard let s = self.session(id), s.canContinue, self.launch(id, command: s.resumeCommand) else { continue }
                    resumed += 1
                }
            }
            // The web bridge belongs to the same install: replace it too.
            WebAccess.shared.startIfEnabled()
            self.scheduleSave()
            completion?(resumed)
        }
    }

    /// The host accepted the connection but didn't answer in time: offer to replace it (one alert at a time).
    func hostNotResponding() {
        hostTimeouts += 1
        guard !hostAlertShown, !CommandLine.arguments.contains("--selftest") else { return }
        hostAlertShown = true
        // Not inside the socket callback: a modal loop there would hold every other reply.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let alert = NSAlert()
            alert.messageText = String(localized: "The session host is not responding")
            alert.informativeText = String(localized: "New sessions can't start. Restarting the host stops the sessions it was running; agents with a saved conversation are resumed afterwards.")
            alert.addButton(withTitle: String(localized: "Restart Session Host"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            let restart = alert.runModal() == .alertFirstButtonReturn
            self.hostAlertShown = false
            if restart { self.restartHost() }
        }
    }

    func confirmRestartHost(completion: ((_ resumed: Int) -> Void)? = nil) {
        let live = sessions.filter { terminals.isRunning($0.id) }
        if !live.isEmpty {
            let resumable = live.filter(\.canContinue).count
            let alert = NSAlert()
            alert.messageText = String(localized: "Restart the session host?")
            alert.informativeText = String(localized: "Running sessions that will be stopped: \(live.count). Agents with a saved conversation are resumed afterwards: \(resumable). The rest stay stopped.")
            alert.addButton(withTitle: String(localized: "Restart"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        restartHost(completion: completion)
    }

    /// Deletes the session, asking first if its process is still running.
    func confirmDeleteSession(_ id: UUID) {
        guard let s = session(id) else { return }
        let team = workers(of: id)
        let running = ([s] + team).filter { terminals.isRunning($0.id) }.count
        if running > 0 || !team.isEmpty {
            let alert = NSAlert()
            alert.messageText = String(localized: "Delete “\(s.title)”?")
            if team.isEmpty {
                alert.informativeText = String(localized: "Running sessions that will be stopped: \(running).")
            } else {
                alert.informativeText = String(localized: "Its \(team.count) workers and their worktrees are deleted too. Branches are kept. A worktree with uncommitted changes stays, with its session. Running sessions that will be stopped: \(running).")
            }
            alert.addButton(withTitle: String(localized: "Delete"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        guard !team.isEmpty else { return deleteSession(id) }
        Task { @MainActor in
            let kept = await deleteWithWorkers(id)
            guard kept > 0 else { return }
            let note = NSAlert()
            note.messageText = String(localized: "\(kept) workers were kept")
            note.informativeText = String(localized: "Their worktrees have uncommitted changes.")
            note.runModal()
        }
    }

    /// Removes the project and its sessions, asking first if any of them is still running.
    func confirmRemoveProject(_ project: Project) {
        let running = sessions.filter { $0.projectID == project.id && terminals.isRunning($0.id) }.count
        if running > 0 {
            let alert = NSAlert()
            alert.messageText = String(localized: "Remove project “\(project.name)”?")
            alert.informativeText = String(localized: "Its sessions are deleted. Running sessions that will be stopped: \(running).")
            alert.addButton(withTitle: String(localized: "Remove"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        removeProject(project)
    }

    /// Archives the session, asking first if the agent is in the middle of a turn or waiting for an answer.
    func confirmArchive(_ id: UUID) {
        guard let s = session(id) else { return }
        let team = workers(of: id)
        if isBusy(s) || team.contains(where: isBusy) {
            let alert = NSAlert()
            alert.messageText = String(localized: "Archive “\(s.title)”?")
            if team.isEmpty {
                alert.informativeText = String(localized: "The agent is working or waiting for your answer. Archiving stops it.")
            } else {
                alert.informativeText = String(localized: "This session or its workers are working or waiting for your answer. Archiving stops them all.")
            }
            alert.addButton(withTitle: String(localized: "Archive"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        archive(id)
    }

    /// Restarts the session, asking first if the agent is in the middle of a turn or waiting for an answer.
    /// Stop from a place where one click is easy to get wrong (a row of icon buttons): asks if the
    /// agent, or one of its workers, is in the middle of something.
    func confirmStop(_ id: UUID) {
        guard let s = session(id) else { return }
        let team = workers(of: id)
        if isBusy(s) || team.contains(where: isBusy) {
            let alert = NSAlert()
            alert.messageText = String(localized: "Stop “\(s.title)”?")
            if team.isEmpty {
                alert.informativeText = String(localized: "The agent is working or waiting for your answer. Stopping ends its process; a saved conversation can be resumed later.")
            } else {
                alert.informativeText = String(localized: "This session or its workers are working or waiting for your answer. Stopping ends them all; saved conversations can be resumed later.")
            }
            alert.addButton(withTitle: String(localized: "Stop"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        stop(id)
    }

    func confirmRestart(_ id: UUID) {
        guard let s = session(id) else { return }
        if isBusy(s) {
            let alert = NSAlert()
            alert.messageText = String(localized: "Restart “\(s.title)”?")
            alert.informativeText = String(localized: "The agent is working or waiting for your answer. Restarting stops it and starts a new process.")
            alert.addButton(withTitle: String(localized: "Restart"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        restart(id)
    }

    /// Agent sessions with a command to start a fresh conversation (`/clear`, `/new`); not shells.
    func offersClearContext(_ s: Session) -> Bool {
        s.sandbox == nil && AgentClear.command(for: s.command) != nil && terminals.isRunning(s.id)
    }

    /// Ready for a prompt: typed into a permission dialog, the command would answer it instead.
    func canClearContext(_ s: Session) -> Bool {
        guard offersClearContext(s) else { return false }
        switch s.status {
        case .idle, .working: return true
        case .needsInput: return !s.permissionPending
        default: return false
        }
    }

    /// The agent starts a new conversation in the same process; its hooks then report the new
    /// conversation id, which resume uses from then on.
    func clearContext(_ id: UUID) {
        guard let s = session(id), canClearContext(s), let command = AgentClear.command(for: s.command) else { return }
        terminals.sendLine(id, command)
    }

    func confirmClearContext(_ id: UUID) {
        guard let s = session(id), canClearContext(s) else { return }
        if s.status == .working {
            let alert = NSAlert()
            alert.messageText = String(localized: "Clear the context of “\(s.title)”?")
            alert.informativeText = String(localized: "The agent is working. Clearing starts a new conversation and its current work may be lost; the previous conversation can no longer be resumed from Terminaly.")
            alert.addButton(withTitle: String(localized: "Clear Context"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        clearContext(id)
    }

    /// Restarts the agent so it reads its settings again (e.g. which MCP servers to start),
    /// continuing its conversation when it has one saved.
    func confirmReload(_ id: UUID) {
        guard let s = session(id) else { return }
        guard s.resumeCommand != nil else { return confirmRestart(id) }
        if isBusy(s) {
            let alert = NSAlert()
            alert.messageText = String(localized: "Restart “\(s.title)”?")
            alert.informativeText = String(localized: "The agent is working or waiting for your answer. Restarting stops it and starts a new process.")
            alert.addButton(withTitle: String(localized: "Restart"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        resume(id)
    }

    private func isBusy(_ s: Session) -> Bool {
        (s.status == .working || s.status == .needsInput) && terminals.isRunning(s.id)
    }
}

// MARK: Workspaces

extension AppStore {
    /// Writes the live layout back into the selected workspace.
    fileprivate func commitLayout() {
        guard let i = workspaces.firstIndex(where: { $0.id == selectedWorkspaceID }) else { return }
        workspaces[i].layout = layout
    }

    fileprivate func clearFromLayouts(_ sessionID: UUID) {
        layout = layout.clearing(sessionID)
        for i in workspaces.indices { workspaces[i].layout = workspaces[i].layout.clearing(sessionID) }
    }

    func selectWorkspace(_ id: UUID) {
        guard id != selectedWorkspaceID, let ws = workspaces.first(where: { $0.id == id }) else { return }
        commitLayout()
        selectedWorkspaceID = id
        zoomedLeafID = nil
        layout = ws.layout
        focusedLeafID = layout.leafIDs.first { layout.sessionID(inLeaf: $0) != nil } ?? layout.leafIDs.first
        selectedSessionID = focusedLeafID.flatMap { layout.sessionID(inLeaf: $0) }
        if let sid = selectedSessionID {
            update(sid) { $0.unread = false }
            terminals.focus(sid)
        }
        scheduleSave()
    }

    func cycleWorkspace(by offset: Int) {
        guard workspaces.count > 1, let i = workspaces.firstIndex(where: { $0.id == selectedWorkspaceID }) else { return }
        selectWorkspace(workspaces[(i + offset + workspaces.count) % workspaces.count].id)
    }

    func selectWorkspace(at index: Int) {
        guard workspaces.indices.contains(index) else { return }
        selectWorkspace(workspaces[index].id)
    }

    /// Creates a workspace, switches to it and starts renaming it.
    @discardableResult
    func addWorkspace(name: String? = nil) -> Workspace {
        let color = FolderColor.allCases[workspaces.count % FolderColor.allCases.count]
        let symbol = Workspace.symbols[workspaces.count % Workspace.symbols.count]
        let ws = Workspace(name: name ?? String(localized: "Workspace \(workspaces.count + 1)"), symbol: symbol, color: color)
        workspaces.append(ws)
        selectWorkspace(ws.id)
        if name == nil { renamingWorkspaceID = ws.id }
        scheduleSave()
        return ws
    }

    func renameWorkspace(_ id: UUID, to name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, let i = workspaces.firstIndex(where: { $0.id == id }) else { return }
        workspaces[i].name = String(n.prefix(40))
        scheduleSave()
    }

    func setWorkspaceStyle(_ id: UUID, symbol: String? = nil, color: FolderColor? = nil) {
        guard let i = workspaces.firstIndex(where: { $0.id == id }) else { return }
        if let symbol { workspaces[i].symbol = symbol }
        if let color { workspaces[i].color = color }
        scheduleSave()
    }

    /// Deletes a workspace; its projects (and their sessions) move to the neighbouring one.
    func deleteWorkspace(_ id: UUID) {
        guard workspaces.count > 1, let i = workspaces.firstIndex(where: { $0.id == id }) else { return }
        let heir = workspaces[i == 0 ? 1 : i - 1]
        if selectedWorkspaceID == id { selectWorkspace(heir.id) }
        for j in projects.indices where projects[j].workspaceID == id { projects[j].workspaceID = heir.id }
        workspaces.remove(at: i)
        scheduleSave()
    }

    func moveWorkspace(_ id: UUID, by offset: Int) {
        guard let i = workspaces.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard workspaces.indices.contains(j) else { return }
        workspaces.swapAt(i, j)
        scheduleSave()
    }

    /// Moves a project to another workspace; its sessions leave the old workspace's panes.
    func moveProject(_ projectID: UUID, to workspaceID: UUID) {
        guard let i = projects.firstIndex(where: { $0.id == projectID }),
              projects[i].workspaceID != workspaceID,
              workspaces.contains(where: { $0.id == workspaceID }) else { return }
        projects[i].workspaceID = workspaceID
        for s in sessions where s.projectID == projectID { clearFromLayouts(s.id) }
        if let sid = selectedSessionID, session(sid)?.projectID == projectID { selectedSessionID = nil }
        scheduleSave()
    }
}

// MARK: Swarm

extension AppStore {
    /// Sessions this one started (`tly new` run inside it) that are listed with it.
    func workers(of id: UUID) -> [Session] {
        SessionOrder.workers(of: id, in: sessions)
    }

    /// Sidebar order: every session followed by its workers. A worker whose parent is gone,
    /// archived or in another project is listed on its own.
    func sidebarSessions(in project: Project) -> [(session: Session, isWorker: Bool)] {
        SessionOrder.sidebar(sessions, project: project.id)
    }

    func toggleWorkersCollapsed(_ id: UUID) {
        update(id) { $0.workersCollapsed = $0.workersCollapsed == true ? nil : true }
        scheduleSave()
    }

    /// Replaces the layout with a grid of the session and its workers.
    func showSwarm(_ id: UUID) {
        let ids = [id] + workers(of: id).map(\.id)
        guard ids.count > 1 else { return show(id) }
        if let ws = workspace(of: id), ws.id != selectedWorkspaceID { selectWorkspace(ws.id) }
        // A second Show Swarm must not replace the user's layout with the previous grid.
        if let wid = selectedWorkspaceID, layoutsBeforeSwarm[wid] == nil { layoutsBeforeSwarm[wid] = layout }
        let columns = Int(Double(ids.count).squareRoot().rounded(.up))
        let rows: [PaneNode] = stride(from: 0, to: ids.count, by: columns).map { start in
            let leaves = ids[start..<min(start + columns, ids.count)].map { PaneNode.leaf(id: UUID(), sessionID: $0) }
            return leaves.count == 1 ? leaves[0] : .split(id: UUID(), axis: .horizontal, children: leaves)
        }
        layout = rows.count == 1 ? rows[0] : .split(id: UUID(), axis: .vertical, children: rows)
        zoomedLeafID = nil
        focusedLeafID = layout.leaf(showing: id)
        selectedSessionID = id
        for sid in ids { update(sid) { $0.unread = false } }
        terminals.focus(id)
        scheduleSave()
    }

    /// The selected workspace has a layout from before Show Swarm to go back to.
    var canRestoreLayoutBeforeSwarm: Bool {
        selectedWorkspaceID.map { layoutsBeforeSwarm[$0] != nil } ?? false
    }

    /// Puts back the layout the selected workspace had before Show Swarm, without the sessions
    /// that were deleted, archived or moved to another workspace since.
    func restoreLayoutBeforeSwarm() {
        guard let wid = selectedWorkspaceID, var kept = layoutsBeforeSwarm.removeValue(forKey: wid) else { return }
        for sid in kept.sessionIDs {
            if let s = session(sid), !s.archived, s.projectID == Project.home.id || workspace(of: sid)?.id == wid { continue }
            kept = kept.clearing(sid)
        }
        layout = kept
        zoomedLeafID = nil
        focusedLeafID = selectedSessionID.flatMap { layout.leaf(showing: $0) }
            ?? layout.leafIDs.first { layout.sessionID(inLeaf: $0) != nil } ?? layout.leafIDs.first
        selectedSessionID = focusedLeafID.flatMap { layout.sessionID(inLeaf: $0) }
        if let sid = selectedSessionID { terminals.focus(sid) }
        scheduleSave()
    }

    /// Workers with nothing left to do: their turn is over, or their process is gone.
    func finishedWorkers(of id: UUID) -> [Session] {
        workers(of: id).filter { $0.status == .idle || $0.status == .exited || !terminals.isRunning($0.id) }
    }

    /// Deletes the finished workers and their worktrees (branches are kept). A worktree with
    /// uncommitted changes is not removed, and its session stays as it is. Returns how many stayed.
    func removeFinishedWorkers(of id: UUID) async -> Int {
        await removeWorkers(finishedWorkers(of: id))
    }

    /// Deletes the session and its workers, with the workers' worktrees (branches are kept).
    /// A worker whose worktree has uncommitted changes stays, running or not, as a session of
    /// its own. Returns how many stayed.
    func deleteWithWorkers(_ id: UUID) async -> Int {
        let kept = await removeWorkers(workers(of: id))
        for w in workers(of: id) { update(w.id) { $0.parentID = nil } }
        deleteSession(id)
        return kept
    }

    private func removeWorkers(_ list: [Session]) async -> Int {
        var kept = 0
        for w in list {
            // Shared worktrees (the parent's own, or another session's) are not this worker's to remove.
            let shared = sessions.contains { $0.id != w.id && $0.worktreePath == w.worktreePath }
            if let path = w.worktreePath, !shared, let p = project(w.projectID) {
                do {
                    try await Git.removeWorktree(repo: p.path, path: path)
                } catch {
                    kept += 1
                    continue
                }
            }
            deleteSession(w.id)
        }
        return kept
    }
}

// MARK: Worktrees

extension AppStore {
    /// Creates `<repo>.worktrees/<branch>` and starts the preset there.
    @discardableResult
    func newWorktreeSession(preset: Preset, in project: Project, branch rawBranch: String,
                            sandboxAgent: String? = nil) async throws -> Session? {
        let branch = Git.sanitizeBranch(rawBranch)
        guard !branch.isEmpty else { throw Git.Failure(message: String(localized: "Enter a branch name.")) }
        let path = try await Git.addWorktree(repo: project.path, branch: branch)
        if let sandboxAgent {
            return newSandboxSession(agent: sandboxAgent, in: project, worktreePath: path, branch: branch)
        }
        return newSession(preset: preset, in: project, worktreePath: path, branch: branch)
    }

    /// Removes the session's worktree (refuses if it has uncommitted changes) and the session.
    func removeWorktree(of id: UUID) async throws {
        guard let s = session(id), let path = s.worktreePath, let p = project(s.projectID) else { return }
        // The process is only stopped (by deleteSession) once git has removed the folder: when git
        // refuses, the agent keeps running untouched.
        try await Git.removeWorktree(repo: p.path, path: path)
        deleteSession(id)
    }
}
