import Foundation
import SwiftUI
import TerminalyKit

/// Named group of projects with its own pane layout.
struct Workspace: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var symbol: String = "square.stack.3d.up.fill"
    var color: FolderColor = .blue
    var layout: PaneNode = .empty()

    static let symbols = [
        "square.stack.3d.up.fill", "briefcase.fill", "house.fill", "hammer.fill", "flask.fill",
        "graduationcap.fill", "gamecontroller.fill", "paintbrush.fill", "leaf.fill", "bolt.fill",
        "star.fill", "heart.fill", "globe", "server.rack", "cpu", "book.fill",
    ]
}

struct Project: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var path: String
    var color: FolderColor = .blue
    var collapsed = false
    /// nil only in state files written before workspaces existed; fixed on load.
    var workspaceID: UUID?
    /// Presets launched together by "Start All" (optional so older state files decode).
    var startupPresetIDs: [UUID]?

    /// What sessions without a project belong to: the home folder, in no workspace and listed in all of
    /// them. Never in `AppStore.projects` nor saved; its sessions are, with this id as their project.
    static let home = Project(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)),
                              name: "~", path: NSHomeDirectory(), color: .gray)
}

enum FolderColor: String, Codable, CaseIterable {
    case blue, purple, pink, red, orange, yellow, green, gray

    var color: Color {
        let (r, g, b) = rgb
        return Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255)
    }
}

struct Preset: Identifiable, Codable, Hashable {
    var id = UUID()
    var label: String
    /// Command run inside the user's login shell. Empty = plain shell.
    var command: String
    var symbol: String = "terminal"

    static let defaults: [Preset] = [
        Preset(label: "Shell", command: "", symbol: "terminal"),
        Preset(label: "Claude", command: "claude", symbol: "sparkles"),
        Preset(label: "Codex", command: "codex", symbol: "chevron.left.forwardslash.chevron.right"),
    ]
}

/// What the agent inside a session is doing, as reported by hooks or inferred from output.
enum SessionStatus: String, Codable {
    case starting
    case working       // agent busy / output flowing
    case idle          // agent finished its turn, waiting for a new prompt
    case needsInput    // agent asks for permission or input
    case paused        // processes stopped (SIGSTOP) by the user
    case exited

    var label: String {
        switch self {
        case .starting: String(localized: "Starting")
        case .working: String(localized: "Working")
        case .idle: String(localized: "Ready")
        case .needsInput: String(localized: "Needs input")
        case .paused: String(localized: "Paused")
        case .exited: String(localized: "Exited")
        }
    }

    var tint: Color { dot }
}

struct Session: Identifiable, Codable, Hashable {
    var id = UUID()
    var projectID: UUID
    var title: String
    var command: String
    var symbol: String
    var createdAt = Date()
    var archived = false
    var pinned = false
    var userTitled = false
    /// Agent conversation id (Claude `session_id`) for `--resume`.
    var agentSessionID: String?
    /// Git worktree this session runs in (instead of the project folder), and its branch.
    var worktreePath: String?
    var branch: String?
    /// The session that started this one (`tly new` run inside it): its workers are grouped under it.
    var parentID: UUID?
    /// Its workers are hidden in the sidebar.
    var workersCollapsed: Bool?
    /// The Docker sandbox (`sbx`) this session shows. Starting the session again reopens it.
    var sandbox: String?
    /// Runtime-only state, not persisted.
    var status: SessionStatus = .starting
    var unread = false
    var exitCode: Int32?
    var statusChangedAt = Date()
    /// The agent is showing a permission dialog; Allow/Deny can answer it.
    var permissionPending = false
    var attentionDetail: String?
    /// What a working agent is doing right now ("Bash: npm test"), from its tool hooks.
    var activity: String?

    enum CodingKeys: String, CodingKey {
        case id, projectID, title, command, symbol, createdAt, archived, pinned, userTitled, agentSessionID,
             worktreePath, branch, parentID, workersCollapsed, sandbox
    }

    /// Command that continues the agent's last conversation, when the agent supports it.
    var resumeCommand: String? { AgentResume.command(for: command, agentSessionID: agentSessionID) }

    /// Started again, it goes back into its sandbox, which may still be named after the folder only
    /// (`sbx run claude`, from before sandboxes were tracked). Text only: no filesystem access.
    var isSandboxed: Bool {
        if sandbox != nil { return true }
        let words = command.split(separator: " ")
        return words.count == 3 && URL(fileURLWithPath: String(words[0])).lastPathComponent == "sbx"
            && words[1] == "run" && Sandbox.agents.contains(String(words[2]))
    }

    /// Starting it again continues where it was: its saved conversation, or its sandbox.
    var canContinue: Bool { isSandboxed || resumeCommand != nil }
}

/// Recursive split layout. A leaf shows one session (or nothing).
indirect enum PaneNode: Codable, Hashable, Identifiable {
    case leaf(id: UUID, sessionID: UUID?)
    case split(id: UUID, axis: SplitAxis, children: [PaneNode])

    var id: UUID {
        switch self {
        case .leaf(let id, _), .split(let id, _, _): id
        }
    }

    static func empty() -> PaneNode { .leaf(id: UUID(), sessionID: nil) }

    var leafIDs: [UUID] {
        switch self {
        case .leaf(let id, _): [id]
        case .split(_, _, let children): children.flatMap(\.leafIDs)
        }
    }

    var sessionIDs: [UUID] {
        switch self {
        case .leaf(_, let sid): sid.map { [$0] } ?? []
        case .split(_, _, let children): children.flatMap(\.sessionIDs)
        }
    }

    func sessionID(inLeaf leafID: UUID) -> UUID? {
        switch self {
        case .leaf(let id, let sid): id == leafID ? sid : nil
        case .split(_, _, let children): children.lazy.compactMap { $0.sessionID(inLeaf: leafID) }.first
        }
    }

    func leaf(showing sessionID: UUID) -> UUID? {
        switch self {
        case .leaf(let id, let sid): sid == sessionID ? id : nil
        case .split(_, _, let children): children.lazy.compactMap { $0.leaf(showing: sessionID) }.first
        }
    }

    /// Returns a copy with `transform` applied to the leaf with `leafID`.
    func mapLeaf(_ leafID: UUID, _ transform: (PaneNode) -> PaneNode) -> PaneNode {
        switch self {
        case .leaf(let id, _):
            return id == leafID ? transform(self) : self
        case .split(let id, let axis, let children):
            return .split(id: id, axis: axis, children: children.map { $0.mapLeaf(leafID, transform) })
        }
    }

    /// Clears `sessionID` from any leaf that shows it.
    func clearing(_ sessionID: UUID) -> PaneNode {
        switch self {
        case .leaf(let id, let sid):
            return sid == sessionID ? .leaf(id: id, sessionID: nil) : self
        case .split(let id, let axis, let children):
            return .split(id: id, axis: axis, children: children.map { $0.clearing(sessionID) })
        }
    }

    /// Removes a leaf; collapses splits left with one child. Returns nil if nothing remains.
    func removing(_ leafID: UUID) -> PaneNode? {
        switch self {
        case .leaf(let id, _):
            return id == leafID ? nil : self
        case .split(let id, let axis, let children):
            let kept = children.compactMap { $0.removing(leafID) }
            if kept.isEmpty { return nil }
            if kept.count == 1 { return kept[0] }
            return .split(id: id, axis: axis, children: kept)
        }
    }
}

enum SplitAxis: String, Codable {
    case horizontal  // side by side
    case vertical    // stacked
}

struct PersistedState: Codable {
    var projects: [Project] = []
    var sessions: [Session] = []
    var presets: [Preset] = Preset.defaults
    /// Layout before workspaces existed; migrated into the first workspace.
    var layout: PaneNode = .empty()
    var selectedSessionID: UUID?
    // Optional so older state files still decode.
    var workspaces: [Workspace]?
    var selectedWorkspaceID: UUID?
}
