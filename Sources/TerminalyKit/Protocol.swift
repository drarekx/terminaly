import Foundation

/// Wire format between the app/CLI and the `tly` daemon over a Unix socket:
///   [UInt32 big-endian length][UInt8 kind][payload]
/// `json` carries a `Message`; `output`/`input` carry a 16-byte session UUID followed by raw terminal bytes.
public enum FrameKind: UInt8 {
    case json = 1
    case output = 2
    case input = 3
}

public struct Frame {
    public let kind: FrameKind
    public let payload: [UInt8]

    public static func json(_ message: Message) -> [UInt8] {
        let data = (try? JSONEncoder().encode(message)) ?? Data()
        return encode(.json, [UInt8](data))
    }

    public static func data(_ kind: FrameKind, session: UUID, bytes: some Collection<UInt8>) -> [UInt8] {
        var payload = session.bytes
        payload.append(contentsOf: bytes)
        return encode(kind, payload)
    }

    static func encode(_ kind: FrameKind, _ payload: [UInt8]) -> [UInt8] {
        let len = UInt32(payload.count + 1)
        var out: [UInt8] = [UInt8(len >> 24), UInt8((len >> 16) & 0xff), UInt8((len >> 8) & 0xff), UInt8(len & 0xff), kind.rawValue]
        out.reserveCapacity(payload.count + 5)
        out.append(contentsOf: payload)
        return out
    }

    /// The frame re-encoded for the wire.
    public var bytes: [UInt8] { Frame.encode(kind, payload) }

    public var message: Message? {
        guard kind == .json else { return nil }
        return try? JSONDecoder().decode(Message.self, from: Data(payload))
    }

    /// For output/input frames: (session, bytes).
    public var sessionData: (UUID, ArraySlice<UInt8>)? {
        guard kind != .json, payload.count >= 16 else { return nil }
        return (UUID(bytes: payload[0..<16]), payload[16...])
    }
}

/// Incremental frame parser.
public struct FrameDecoder {
    private var buffer: [UInt8] = []
    private var start = 0
    public static let maxFrame = 16 * 1024 * 1024

    public init() {}

    public enum DecodeError: Error { case oversized, badKind }

    public mutating func append(_ bytes: UnsafeRawBufferPointer) throws -> [Frame] {
        buffer.append(contentsOf: bytes)
        var frames: [Frame] = []
        while buffer.count - start >= 4 {
            let len = Int(buffer[start]) << 24 | Int(buffer[start + 1]) << 16 | Int(buffer[start + 2]) << 8 | Int(buffer[start + 3])
            guard len >= 1, len <= Self.maxFrame else { throw DecodeError.oversized }
            guard buffer.count - start - 4 >= len else { break }
            guard let kind = FrameKind(rawValue: buffer[start + 4]) else { throw DecodeError.badKind }
            frames.append(Frame(kind: kind, payload: Array(buffer[(start + 5)..<(start + 4 + len)])))
            start += 4 + len
        }
        if start > 0 && start == buffer.count {
            buffer.removeAll(keepingCapacity: true)
            start = 0
        } else if start > 64 * 1024 {
            buffer.removeFirst(start)
            start = 0
        }
        return frames
    }
}

/// Flat control message. `type` selects the meaning; unused fields stay nil.
///
/// Requests: hello, list, create, attach, detach, resize, send, kill, remove, logs, result, pause, continue, stats,
/// cronList, cronAdd, cronSet, cronRemove, cronRun, ideaList, ideaAdd, ideaSet, ideaRemove, ideaPolish, ideaLaunch, ideaSay, ideaMerge, ideaDiscard
/// Replies echo `reqID`. Events (no reqID): sessions, status, exited, removed, resized (another client set the size),
/// crons (the scheduled tasks changed), ideas (the ideas changed)
public struct Message: Codable {
    public var type: String
    public var reqID: Int?
    public var id: UUID?
    public var command: String?
    public var cwd: String?
    public var cols: Int?
    public var rows: Int?
    public var text: String?
    public var enter: Bool?
    public var lines: Int?
    public var sessions: [SessionInfo]?
    public var status: String?
    public var detail: String?
    public var notify: Bool?
    public var exitCode: Int32?
    public var error: String?
    public var version: String?
    /// Status events: the agent is showing a permission dialog right now.
    public var permission: Bool?
    /// Agent's own conversation id (Claude `session_id`), learned from hooks; used to resume.
    public var agentSessionID: String?
    /// `stats` reply: usage of each running session's process tree, and of the daemon itself.
    public var usage: [SessionUsage]?
    public var hostUsage: ProcessStats.Usage?
    /// `create`: the session that started this one, a display name, and a first prompt passed to the command.
    public var parent: UUID?
    public var title: String?
    public var prompt: String?
    /// `create` in a worktree made outside the app: the repository it belongs to, and its branch.
    public var projectPath: String?
    public var branch: String?
    /// Turns the session has finished. `send` replies with the count at that moment, so the caller
    /// can wait for the next one instead of racing the status change.
    public var turns: Int?
    /// `create`: the Docker sandbox (`sbx`) the session's command goes into. Kept by the host so whoever
    /// lists the session (the app adopting it, `tly sbx-bridge`) knows which sandbox it shows.
    public var sandbox: String?
    /// Scheduled tasks: `cronList` replies with all of them and the `crons` event carries them after any
    /// change; `cronAdd` takes one and replies with it as kept. `cronSet` turns the one with `id` on or off.
    public var crons: [CronJob]?
    public var cron: CronJob?
    public var enabled: Bool?
    /// Ideas: `ideaList` replies with all of them and the `ideas` event carries them after any change.
    /// `ideaAdd` takes one (folder and text) and replies with it as kept; `ideaSet` takes its text, brief
    /// and whether it is done. `ideaPolish` and `ideaLaunch` answer at once: how it went comes in the event.
    public var ideas: [Idea]?
    public var idea: Idea?

    public init(type: String, reqID: Int? = nil, id: UUID? = nil) {
        self.type = type
        self.reqID = reqID
        self.id = id
    }
}

public struct SessionInfo: Codable, Hashable {
    public var id: UUID
    public var command: String
    public var cwd: String
    public var pid: Int32
    public var running: Bool
    public var status: String
    public var exitCode: Int32?
    public var createdAt: Date
    public var permission: Bool?
    public var agentSessionID: String?
    public var parent: UUID?
    public var title: String?
    public var projectPath: String?
    public var branch: String?
    public var turns: Int?
    /// Same as the `detail` of the last status event: what a working agent is doing, or why it needs input.
    public var detail: String?
    /// The Docker sandbox this session shows, as given to `create`.
    public var sandbox: String?

    public init(id: UUID, command: String, cwd: String, pid: Int32, running: Bool, status: String, exitCode: Int32?, createdAt: Date,
                permission: Bool? = nil, agentSessionID: String? = nil, parent: UUID? = nil, title: String? = nil,
                projectPath: String? = nil, branch: String? = nil, turns: Int? = nil, detail: String? = nil,
                sandbox: String? = nil) {
        self.id = id
        self.sandbox = sandbox
        self.command = command
        self.cwd = cwd
        self.pid = pid
        self.running = running
        self.status = status
        self.exitCode = exitCode
        self.createdAt = createdAt
        self.permission = permission
        self.agentSessionID = agentSessionID
        self.parent = parent
        self.title = title
        self.projectPath = projectPath
        self.branch = branch
        self.turns = turns
        self.detail = detail
    }
}

public struct SessionUsage: Codable, Hashable, Sendable {
    public var id: UUID
    public var usage: ProcessStats.Usage

    public init(id: UUID, usage: ProcessStats.Usage) {
        self.id = id
        self.usage = usage
    }
}

public enum TerminalyPaths {
    public static let protocolVersion = "3"

    public static var stateDir: URL {
        let dir = ProcessInfo.processInfo.environment["TERMINALY_STATE_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Terminaly", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return dir
    }

    /// sockaddr_un paths are limited to 104 bytes; fall back to a per-user /tmp name for long state dirs.
    public static var socket: String {
        let path = stateDir.appendingPathComponent("tly.sock").path
        if path.utf8.count < 100 { return path }
        var hash: UInt64 = 1469598103934665603  // FNV-1a
        for b in stateDir.path.utf8 { hash = (hash ^ UInt64(b)) &* 1099511628211 }
        return "/tmp/tly-\(getuid())-\(String(hash, radix: 16)).sock"
    }
    public static var log: String { stateDir.appendingPathComponent("tly.log").path }
}

extension UUID {
    var bytes: [UInt8] {
        withUnsafeBytes(of: uuid) { Array($0) }
    }

    init(bytes: ArraySlice<UInt8>) {
        var u: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        withUnsafeMutableBytes(of: &u) { dst in
            for (i, b) in bytes.enumerated() { dst[i] = b }
        }
        self.init(uuid: u)
    }
}
