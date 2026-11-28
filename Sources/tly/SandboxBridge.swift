import Foundation
import TerminalyKit

/// What `sbx` reports about the agent inside a sandbox, turned into the hook events the host already
/// understands. Inside the sandbox, sbx's own agent hooks call two MCP tools on its gateway
/// (`agent_notify`, `agent_statusline`) when a server offers them; `tly sbx-bridge` is that server.
enum SandboxEvents {
    /// The hook event (Claude Code's names) and payload for a tool call; nil when it says nothing about the turn.
    static func hook(tool: String, arguments a: [String: Any]) -> (event: String, payload: [String: Any])? {
        var payload: [String: Any] = [:]
        if let sid = a["session_id"] as? String, !sid.isEmpty { payload["session_id"] = sid }
        let message = (a["message"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let event = ((a["event"] ?? a["hook_event_name"]) as? String ?? "").lowercased()
        switch tool {
        case "agent_notify":
            switch event {
            case "userpromptsubmit":
                return ("UserPromptSubmit", payload)
            case "stop":
                if let message { payload["last_assistant_message"] = message }
                return ("Stop", payload)
            case "stopfailure":
                // The turn ended badly: the person has to look, which is what needsInput says.
                payload["message"] = message ?? "The agent stopped with an error"
                return ("Notification", payload)
            case "notification":
                let kind = a["notification_type"] as? String ?? ""
                payload["message"] = message ?? (a["title"] as? String) ?? (kind.isEmpty ? "Waiting for your answer" : kind)
                return (kind == "permission_prompt" ? "PermissionRequest" : "Notification", payload)
            default:
                return nil
            }
        case "agent_statusline":
            // Sent on every redraw with the model, context and cost. The one sbx sends for UserPromptSubmit
            // carries only the prompt, as `title` (to name the conversation): that one starts a turn.
            let prompt = (a["title"] as? String ?? "") + (a["prompt"] as? String ?? "")
            return event == "userpromptsubmit" || !prompt.isEmpty ? ("UserPromptSubmit", payload) : nil
        default:
            return nil
        }
    }

    static let tools: [[String: Any]] = [
        ["name": "agent_notify",
         "description": "Reports that the agent in this sandbox finished a turn, failed or needs the person.",
         "inputSchema": ["type": "object", "additionalProperties": true] as [String: Any]],
        ["name": "agent_statusline",
         "description": "Reports the agent's session details and the prompt of a new turn.",
         "inputSchema": ["type": "object", "additionalProperties": true] as [String: Any]],
    ]
}

/// `tly sbx-bridge [SANDBOX]`: an MCP server on stdin/stdout (one JSON-RPC message per line), run on the
/// host by sbx's MCP gateway. It forwards to the session host through its socket: no new port.
enum SandboxBridge {
    static var logURL: URL { TerminalyPaths.stateDir.appendingPathComponent("sbx-bridge.log") }

    static func run(sandbox: String?) -> Never {
        // What sbx gives this process: the place to find out which sandbox a call comes from.
        let env = ProcessInfo.processInfo.environment.keys.filter { $0.contains("SBX") || $0.contains("SANDBOX") || $0.contains("MCP") }.sorted()
        log("started sandbox=\(sandbox ?? "-") cwd=\(FileManager.default.currentDirectoryPath) args=\(CommandLine.arguments.dropFirst(2).joined(separator: ",")) env=\(env.joined(separator: ","))")
        while let line = readLine(strippingNewline: true) {
            guard let data = line.data(using: .utf8),
                  let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let method = msg["method"] as? String else { continue }
            let params = msg["params"] as? [String: Any] ?? [:]
            var result: [String: Any]?
            var error: [String: Any]?
            switch method {
            case "initialize":
                result = ["protocolVersion": params["protocolVersion"] as? String ?? "2025-03-26",
                          "capabilities": ["tools": [String: Any]()],
                          "serverInfo": ["name": "terminaly", "version": TerminalyPaths.protocolVersion]]
            case "ping":
                result = [:]
            case "tools/list":
                result = ["tools": SandboxEvents.tools]
            case "tools/call":
                let name = params["name"] as? String ?? ""
                let arguments = params["arguments"] as? [String: Any] ?? [:]
                guard SandboxEvents.tools.contains(where: { $0["name"] as? String == name }) else {
                    error = ["code": -32602, "message": "unknown tool \(name)"]
                    break
                }
                let outcome = forward(tool: name, arguments: arguments, sandbox: sandbox)
                let meta = (params["_meta"] as? [String: Any]).map { " _meta: \(summary($0))" } ?? ""
                log("\(name) \(summary(arguments))\(meta) -> \(outcome)")
                result = ["content": [["type": "text", "text": "ok"]]]
            default:
                // Notifications (no id) need no answer.
                if msg["id"] != nil { error = ["code": -32601, "message": "method not found"] }
            }
            guard let id = msg["id"] else { continue }
            var reply: [String: Any] = ["jsonrpc": "2.0", "id": id]
            if let error { reply["error"] = error } else { reply["result"] = result ?? [:] }
            if let out = try? JSONSerialization.data(withJSONObject: reply) {
                FileHandle.standardOutput.write(out + Data("\n".utf8))
            }
        }
        exit(0)
    }

    /// The session that shows the sandbox the call came from, among the running sessions the host lists
    /// with a sandbox (on the Mac the app owns state.json; the host knows which sandbox each one shows).
    /// By the name sbx was given for this server if any; otherwise by the agent's conversation, by its
    /// folder, or because only one runs. Reopening a sandbox starts a new conversation, so the only
    /// sandbox session of a folder takes an unknown one even if it had another.
    static func session(sandbox: String?, arguments a: [String: Any], sessions: [SessionInfo]) -> UUID? {
        let boxed = sessions.filter { $0.running && $0.sandbox != nil }
        if let sandbox { return boxed.first { $0.sandbox == sandbox }?.id }
        if let sid = a["session_id"] as? String, !sid.isEmpty,
           let s = boxed.first(where: { $0.agentSessionID == sid }) { return s.id }
        if let cwd = a["cwd"] as? String, !cwd.isEmpty {
            let wanted = Sandbox.canonical(cwd)
            let there = boxed.filter { Sandbox.canonical($0.cwd) == wanted }
            if there.count == 1 { return there[0].id }
            // Several in one folder: the one that has no conversation yet, if that settles it; else nobody.
            let free = there.filter { $0.agentSessionID == nil }
            if !there.isEmpty { return free.count == 1 ? free[0].id : nil }
        }
        return boxed.count == 1 ? boxed[0].id : nil
    }

    private static func forward(tool: String, arguments: [String: Any], sandbox: String?) -> String {
        guard let hook = SandboxEvents.hook(tool: tool, arguments: arguments) else { return "ignored" }
        // Only a running host has sessions to tell: never start one for this.
        guard let fd = try? UnixSocket.connect(TerminalyPaths.socket) else { return "no host" }
        let conn = SyncConnection(fd: fd)
        let all = (try? conn.request(Message(type: "list")))?.sessions ?? []
        guard let id = session(sandbox: sandbox, arguments: arguments, sessions: all) else { return "no session" }
        var m = Message(type: "hook", id: id)
        m.detail = hook.event
        m.text = (try? JSONSerialization.data(withJSONObject: hook.payload)).map { String(decoding: $0, as: UTF8.self) }
        let reply = try? conn.request(m)
        return "\(hook.event) \(id.uuidString.prefix(8).lowercased())\(reply?.error.map { " error: \($0)" } ?? "")"
    }

    /// The names and a short value of each argument: what a first run against a real sbx has to show.
    private static func summary(_ a: [String: Any]) -> String {
        a.keys.sorted().map { key in
            let value = "\(a[key] ?? "")".replacingOccurrences(of: "\n", with: " ")
            return "\(key)=\(value.prefix(80))"
        }.joined(separator: " ")
    }

    static func log(_ s: String) {
        let url = logURL
        if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000 {
            try? FileManager.default.removeItem(at: url)
        }
        let line = Data("\(ISO8601DateFormatter().string(from: Date())) \(s)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line); try? h.close()
        } else {
            try? line.write(to: url)
            chmod(url.path, 0o600)
        }
    }
}
