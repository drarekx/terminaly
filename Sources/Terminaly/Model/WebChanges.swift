import Foundation
import TerminalyKit

/// The web page deletes saved sessions, adds projects, creates workspaces and moves projects between
/// them through `WebChanges`: `tly web` cannot write `state.json`, which is this store's.
extension AppStore {
    /// Applies what the page asked for and takes it out of the file. Called when the host connects
    /// (what was asked with the app closed) and whenever the state folder changes.
    func applyWebChanges() {
        guard FileManager.default.fileExists(atPath: WebChanges.url.path) else { return }
        let changes = WebChanges.load()
        guard !changes.isEmpty else { return }
        // Asked for (and confirmed) on the page, so no question here. Taking the note tells `tly web`
        // that the app does it.
        if changes.restartAt != nil, WebChanges.takeRestart() { restartHost() }
        // Workspaces first: the new projects and the moves may point at them. Not `addWorkspace`, which
        // would switch this window to it.
        for w in changes.workspaces ?? [] where !workspaces.contains(where: { $0.id == w.id }) {
            let n = workspaces.count
            workspaces.append(Workspace(
                id: w.id, name: String(w.name.prefix(40)),
                symbol: w.symbol.flatMap { Workspace.symbols.contains($0) ? $0 : nil } ?? Workspace.symbols[n % Workspace.symbols.count],
                color: w.color.flatMap(FolderColor.init(rawValue:)) ?? FolderColor.allCases[n % FolderColor.allCases.count]))
        }
        for p in changes.projects ?? [] where !projects.contains(where: { $0.path == p.path }) {
            let workspace = p.workspaceID.flatMap { id in workspaces.contains { $0.id == id } ? id : nil }
            projects.append(Project(id: p.id, name: p.name ?? URL(fileURLWithPath: p.path).lastPathComponent, path: p.path,
                                    color: FolderColor.allCases[projects.count % FolderColor.allCases.count],
                                    workspaceID: workspace ?? selectedWorkspaceID ?? workspaces.first?.id))
        }
        if changes.projects?.isEmpty == false { refreshGitProjects() }
        for m in changes.moves ?? [] { moveProject(m.projectID, to: m.workspaceID) }
        for id in changes.deleted ?? [] where session(id) != nil {
            // As «Delete» here: workers go with their lead, except those whose worktree has changes.
            if workers(of: id).isEmpty {
                deleteSession(id)
            } else {
                Task { _ = await deleteWithWorkers(id) }
            }
        }
        // Saved before the note is dropped: until then the page shows the note, afterwards the file.
        saveNow()
        WebChanges.update { pending in
            pending.deleted?.removeAll { (changes.deleted ?? []).contains($0) }
            pending.projects?.removeAll { p in (changes.projects ?? []).contains { $0.id == p.id } }
            pending.workspaces?.removeAll { w in (changes.workspaces ?? []).contains { $0.id == w.id } }
            pending.moves?.removeAll { (changes.moves ?? []).contains($0) }
        }
    }

    /// Any write in the state folder wakes this; without a note from the page it costs one `stat`.
    func watchWebChanges() {
        guard webChangesSource == nil else { return }
        let fd = open(TerminalyPaths.stateDir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.applyWebChanges() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        webChangesSource = source
    }
}
