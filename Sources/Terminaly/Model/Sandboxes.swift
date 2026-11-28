import AppKit
import Foundation
import TerminalyKit

/// Docker sandbox sessions (`sbx`): the agent runs in a microVM whose workspace is the session's folder.
/// The sandbox outlives the session, so the session only keeps its name and reopens it when started again.
extension AppStore {
    /// Starts `agent` in a new sandbox named after the folder (the worktree, in a worktree session).
    @discardableResult
    func newSandboxSession(agent: String, in project: Project, worktreePath: String? = nil, branch: String? = nil) -> Session? {
        guard sandboxesAvailable, Sandbox.agents.contains(agent) else { return nil }
        let folder = worktreePath ?? project.path
        let label = agent.prefix(1).uppercased() + agent.dropFirst()
        var s = Session(projectID: project.id, title: label, command: "",
                        symbol: presets.first { $0.command == agent }?.symbol ?? "shippingbox")
        let name = Sandbox.defaultName(folder: folder, session: s.id)
        s.command = Sandbox.createCommand(name: name, agent: agent, bridgeTly: Sandbox.bridgeLoader(tlyPath: DaemonClient.tlyPath))
        s.sandbox = name
        let n = sessions.filter { $0.projectID == project.id && $0.sandbox != nil && $0.command.hasSuffix(" \(agent)") }.count + 1
        if n > 1 { s.title = "\(label) \(n)" }
        s.worktreePath = worktreePath
        s.branch = branch
        sessions.append(s)
        terminals.start(s, cwd: folder)
        show(s.id)
        scheduleSave()
        return s
    }

    /// A row of the "Sandboxes" sheet: a sandbox whose workspace is the project's folder or the
    /// worktree of one of its sessions, and the session that shows it, if any.
    struct ProjectSandbox: Identifiable, Equatable {
        var info: Sandbox.Info
        var sessionID: UUID?
        /// The folder it works on: the project's, or a session's worktree.
        var folder: String
        var id: String { info.name }
    }

    /// Runs sbx: call it off the main thread with what `sandboxQuery(for:)` returns.
    nonisolated static func projectSandboxes(_ query: SandboxQuery) throws -> [ProjectSandbox] {
        let folders = Dictionary(query.folders.map { (Sandbox.canonical($0), $0) }, uniquingKeysWith: { a, _ in a })
        return try Sandbox.list().compactMap { info in
            guard let folder = info.workspaces.lazy.compactMap({ folders[Sandbox.canonical($0)] }).first else { return nil }
            return ProjectSandbox(info: info, sessionID: query.sessions[info.name], folder: folder)
        }
        .sorted { $0.info.name < $1.info.name }
    }

    struct SandboxQuery: Sendable {
        var folders: [String]
        /// Sandbox name → the saved session that shows it (any project: the name is what matters).
        var sessions: [String: UUID]
    }

    func sandboxQuery(for project: Project) -> SandboxQuery {
        let folders = [project.path] + sessions.filter { $0.projectID == project.id }.compactMap(\.worktreePath)
        let shown = Dictionary(sessions.compactMap { s in s.sandbox.map { ($0, s.id) } }, uniquingKeysWith: { a, _ in a })
        return SandboxQuery(folders: folders, sessions: shown)
    }

    /// Its session, started if it is not running; with none, a new session that reopens it.
    func openSandbox(_ box: ProjectSandbox, in project: Project) {
        if let id = box.sessionID, let s = session(id) {
            if terminals.isRunning(id) { show(id) } else { restart(s.id) }
            return
        }
        let agent = box.info.agent.flatMap { Sandbox.agents.contains($0) ? $0 : nil }
        let label = agent.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? box.info.name
        var s = Session(projectID: project.id, title: label, command: Sandbox.reopenCommand(name: box.info.name),
                        symbol: agent.flatMap { a in presets.first { $0.command == a }?.symbol } ?? "shippingbox")
        s.sandbox = box.info.name
        if box.folder != project.path {
            s.worktreePath = box.folder
            s.branch = sessions.first { $0.worktreePath == box.folder }?.branch
        }
        s.status = .exited
        sessions.append(s)
        scheduleSave()
        // Through the reopen path: sbx is asked first, and the status bridge loaded if registered.
        restart(s.id)
    }

    /// Deletes the sandbox (the agent's microVM and what it kept there; the folder on the Mac stays),
    /// after asking. The session that showed it stays, stopped: it can no longer be started.
    func confirmDeleteSandbox(_ box: ProjectSandbox, completion: @escaping (Error?) -> Void) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Delete the sandbox “\(box.info.name)”?")
        if let title = box.sessionID.flatMap({ session($0)?.title }) {
            alert.informativeText = String(localized: "Its virtual machine and everything installed in it are deleted. The project folder is not touched. The session “\(title)” is stopped and can no longer be started.")
        } else {
            alert.informativeText = String(localized: "Its virtual machine and everything installed in it are deleted. The project folder is not touched.")
        }
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if let id = box.sessionID, terminals.isRunning(id) { stop(id) }
        let name = box.info.name
        Task {
            let error = await Task.detached { () -> Error? in
                do { try Sandbox.remove(name); return nil } catch { return error }
            }.value
            completion(error)
        }
    }
}
