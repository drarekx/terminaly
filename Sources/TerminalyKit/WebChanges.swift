import Foundation

/// What the web page asked for that only the app can do, because the app owns `state.json`:
/// deleting a saved session, adding a project, creating a workspace and moving a project to another
/// one. `tly web` notes it here and the app applies it,
/// at once if it is running or the next time it opens. Until then the page already sees the
/// result: `tly web` reads `state.json` through `merged`.
public struct WebChanges: Codable, Equatable {
    public struct NewProject: Codable, Equatable {
        public var id: UUID
        public var path: String
        public var name: String?
        /// The workspace the page was showing; the app's current one if it is gone.
        public var workspaceID: UUID?

        public init(id: UUID = UUID(), path: String, name: String? = nil, workspaceID: UUID? = nil) {
            self.id = id
            self.path = path
            self.name = name
            self.workspaceID = workspaceID
        }
    }

    public struct NewWorkspace: Codable, Equatable {
        public var id: UUID
        public var name: String
        /// Raw values of the app's own lists; the app picks one itself when it does not know them.
        public var symbol: String?
        public var color: String?

        public init(id: UUID = UUID(), name: String, symbol: String? = nil, color: String? = nil) {
            self.id = id
            self.name = name
            self.symbol = symbol
            self.color = color
        }
    }

    public struct Move: Codable, Equatable {
        public var projectID: UUID
        public var workspaceID: UUID

        public init(projectID: UUID, workspaceID: UUID) {
            self.projectID = projectID
            self.workspaceID = workspaceID
        }
    }

    public var deleted: [UUID]?
    public var projects: [NewProject]?
    public var workspaces: [NewWorkspace]?
    /// At most one per project: the last place asked for.
    public var moves: [Move]?
    /// When the page asked to restart the session host. The app takes the note and does it; with the
    /// app closed nobody does, and `tly web` takes it back and restarts the host itself.
    public var restartAt: Date?

    public init() {}

    public var isEmpty: Bool {
        (deleted ?? []).isEmpty && (projects ?? []).isEmpty && (workspaces ?? []).isEmpty && (moves ?? []).isEmpty
            && restartAt == nil
    }

    /// Takes the restart note, if it is there: whoever gets `true` is the one who restarts. An old note
    /// (the bridge died before taking it back) is dropped: nobody is waiting for that restart any more.
    public static func takeRestart(maxAge: TimeInterval = 15) -> Bool {
        var mine = false
        update {
            mine = $0.restartAt.map { abs($0.timeIntervalSinceNow) < maxAge } ?? false
            $0.restartAt = nil
        }
        return mine
    }

    public static var url: URL { TerminalyPaths.stateDir.appendingPathComponent("web-changes.json") }

    public static func load() -> WebChanges {
        guard let data = try? Data(contentsOf: url),
              let changes = try? JSONDecoder().decode(WebChanges.self, from: data) else { return WebChanges() }
        return changes
    }

    /// Reads, changes and writes the file under a lock: `tly web` adds to it while the app takes from it.
    @discardableResult
    public static func update(_ body: (inout WebChanges) -> Void) -> WebChanges {
        let lock = open(url.path + ".lock", O_CREAT | O_RDWR, 0o600)
        if lock >= 0 { flock(lock, LOCK_EX) }
        defer { if lock >= 0 { flock(lock, LOCK_UN); close(lock) } }
        var changes = load()
        let before = changes
        body(&changes)
        guard changes != before else { return changes }
        if changes.isEmpty {
            try? FileManager.default.removeItem(at: url)
        } else if let data = try? JSONEncoder().encode(changes) {
            try? data.write(to: url, options: .atomic)
            chmod(url.path, 0o600)
        }
        return changes
    }
}
