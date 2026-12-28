import Darwin
import Foundation

/// Settings for `tly web`, shared by the app (which edits them) and the web bridge (which reads them at start).
/// Stored in `web.json` in the state dir with 0600 permissions because it holds the access token.
public struct WebConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var port: Int
    public var token: String
    /// Pages of other machines that may connect here ("http://my-mac:7878"), so one page can show
    /// several machines. They still need this machine's token. Optional: older files don't have it.
    public var allowedOrigins: [String]?

    public static let defaultPort = 7878

    public init(enabled: Bool = false, port: Int = WebConfig.defaultPort, token: String = WebConfig.newToken()) {
        self.enabled = enabled
        self.port = port
        self.token = token
    }

    /// 32 random bytes as hex: long enough that guessing over the network is hopeless.
    public static func newToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        arc4random_buf(&bytes, bytes.count)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// The address of a page as browsers send it in `Origin`: scheme, host and port, without the default
    /// port. Whatever follows (a path, the token of a pasted link) is dropped. Nil if it is not a web address.
    public static func origin(from text: String) -> String? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "http://" + text }
        guard let url = URLComponents(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        guard let port = url.port, port != (scheme == "https" ? 443 : 80) else { return "\(scheme)://\(host)" }
        return "\(scheme)://\(host):\(port)"
    }

    public func allows(origin: String) -> Bool {
        (allowedOrigins ?? []).contains(origin)
    }

    public static let minPasswordLength = 12

    /// A password the person chose takes the token's place (so a password manager can hold it). The
    /// page is plain HTTP and guessing is only slowed down, so short ones are refused. Nil if not usable.
    public static func password(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (minPasswordLength...256).contains(trimmed.count),
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return trimmed
    }

    /// `token=…` for the link's fragment: a chosen password may hold characters a URL would mangle.
    public var linkFragment: String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return "token=" + (token.addingPercentEncoding(withAllowedCharacters: allowed) ?? token)
    }

    public static var url: URL { TerminalyPaths.stateDir.appendingPathComponent("web.json") }
    public static var pidURL: URL { TerminalyPaths.stateDir.appendingPathComponent("web.pid") }
    public static var logPath: String { TerminalyPaths.stateDir.appendingPathComponent("tly-web.log").path }

    public static func load() -> WebConfig? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WebConfig.self, from: data)
    }

    public func save() throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: Self.url, options: .atomic)
        chmod(Self.url.path, 0o600)
    }

    /// PID of a running `tly web`, if any.
    public static var runningPID: pid_t? {
        guard let text = try? String(contentsOf: pidURL, encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0,
              kill(pid, 0) == 0 else { return nil }
        return pid
    }
}

/// Shared by the app and `tly web` so both resume an agent conversation the same way.
public enum AgentResume {
    /// `claude --resume <id>` (or `opencode --session <id>`, `codex resume <id>`) for sessions that reported their
    /// conversation id; nil otherwise.
    public static func command(for command: String, agentSessionID: String?) -> String? {
        guard let sid = agentSessionID, !sid.isEmpty, let agent = command.split(separator: " ").first else { return nil }
        let safe = sid.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        guard !safe.isEmpty else { return nil }
        switch agent {
        case "claude": return "claude --resume \(safe)"
        case "opencode": return "opencode --session \(safe)"
        case "codex": return "codex resume \(safe)"
        default: return nil
        }
    }
}

/// The agent's own command to start a fresh conversation in the same process.
public enum AgentClear {
    /// `/clear` for Claude, `/new` for Codex and opencode; nil for shells and unknown commands.
    public static func command(for command: String) -> String? {
        switch command.split(separator: " ").first {
        case "claude": return "/clear"
        case "codex", "opencode": return "/new"
        default: return nil
        }
    }
}
