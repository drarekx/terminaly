import CryptoKit
import Darwin
import Foundation
import Network
import SystemConfiguration
import TerminalyKit

/// `tly web`: serves the browser UI on the local network and bridges each WebSocket to its own
/// daemon connection. It runs apart from the daemon so a slow or buggy browser can never stall
/// the queue every session shares, and it holds no daemon connection while nobody is connected.
final class WebServer {
    private let config: WebConfig
    private let webRoot: URL
    private let queue = DispatchQueue(label: "tly.web")
    private var listener: NWListener?
    private var bridges: [ObjectIdentifier: WebBridge] = [:]
    private var failedLogins: [Date] = []
    private var signalSources: [DispatchSourceSignal] = []
    /// Dictation without leaving this Mac. One for all the pages: the model downloads once.
    let localVoice = LocalVoice(executable: selfPath)

    /// Files the page may load; anything else is a 404, so no path ever reaches the filesystem.
    private static let files: [String: (name: String, type: String)] = [
        "/": ("index.html", "text/html; charset=utf-8"),
        "/index.html": ("index.html", "text/html; charset=utf-8"),
        "/app.js": ("app.js", "text/javascript; charset=utf-8"),
        "/help.js": ("help.js", "text/javascript; charset=utf-8"),
        "/app.css": ("app.css", "text/css; charset=utf-8"),
        "/xterm.js": ("xterm.js", "text/javascript; charset=utf-8"),
        "/xterm.css": ("xterm.css", "text/css; charset=utf-8"),
        "/addon-fit.js": ("addon-fit.js", "text/javascript; charset=utf-8"),
        "/icon.svg": ("icon.svg", "image/svg+xml"),
        // Home screen install (iOS "Add to Home Screen", Android).
        "/manifest.webmanifest": ("manifest.webmanifest", "application/manifest+json"),
        "/apple-touch-icon.png": ("apple-touch-icon.png", "image/png"),
        "/icon-192.png": ("icon-192.png", "image/png"),
        "/icon-512.png": ("icon-512.png", "image/png"),
    ]

    /// Daemon requests a browser may send. `kill` ends the process but keeps the session (it can be started
    /// again); creating goes through the bridge's own commands, and removing or shutting down stays in the app.
    static let allowedRequests: Set<String> = ["hello", "list", "attach", "detach", "resize", "send", "pause", "continue",
                                               "kill", "stats",
                                               // Scheduled tasks: seen, switched, run and deleted. Never created
                                               // (`cronAdd`): a task carries a command.
                                               "cronList", "cronSet", "cronRun", "cronRemove",
                                               // Ideas: all of it. One carries text, never a command, and
                                               // `ideaAdd` is checked below: only into a project.
                                               "ideaList", "ideaAdd", "ideaSet", "ideaRemove", "ideaPolish", "ideaLaunch",
                                               "ideaSay", "ideaMerge", "ideaDiscard"]

    init(config: WebConfig, webRoot: URL) {
        self.config = config
        self.webRoot = webRoot
        localVoice.onChange = { [weak self] in
            guard let self else { return }
            self.queue.async {
                let summary = self.voiceSummary(VoiceConfig.load())
                for bridge in self.bridges.values { bridge.voiceChanged(summary) }
            }
        }
    }

    /// The web files live in the app bundle (Contents/Resources/web) or, for `swift build`, in the repo.
    static func findWebRoot() -> URL? {
        if let dir = ProcessInfo.processInfo.environment["TERMINALY_WEB_DIR"] { return URL(fileURLWithPath: dir) }
        var dir = URL(fileURLWithPath: selfPath).deletingLastPathComponent()
        let bundled = dir.deletingLastPathComponent().appendingPathComponent("Resources/web")
        if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("index.html").path) { return bundled }
        while dir.path != "/" {
            let candidate = dir.appendingPathComponent("Resources/web")
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("index.html").path) { return candidate }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    func run() -> Never {
        signal(SIGPIPE, SIG_IGN)
        let lockFD = open(TerminalyPaths.stateDir.appendingPathComponent("web.lock").path, O_CREAT | O_RDWR, 0o600)
        guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else {
            log("already running")
            exit(0)
        }
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: config.port)), config.port > 0 else {
            log("invalid port \(config.port)")
            exit(1)
        }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let listener: NWListener
        do {
            listener = try NWListener(using: params, on: port)
        } catch {
            log("listen failed: \(error)")
            exit(1)
        }
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.log("listening on port \(port.rawValue), pid \(getpid()), files \(self?.webRoot.path ?? "")")
            case .failed(let error):
                self?.log("listener failed: \(error)")
                exit(1)
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        listener.start(queue: queue)
        self.listener = listener

        try? "\(getpid())\n".write(to: WebConfig.pidURL, atomically: true, encoding: .utf8)
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: queue)
            src.setEventHandler { [weak self] in
                self?.log("stopping")
                if WebConfig.runningPID == getpid() { try? FileManager.default.removeItem(at: WebConfig.pidURL) }
                exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
        dispatchMain()
    }

    // MARK: HTTP

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        readRequest(conn, buffer: Data())
    }

    private func readRequest(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let request = HTTPRequest(buf) {
                // Whatever follows the headers already belongs to the WebSocket stream.
                let headerEnd = buf.range(of: Data("\r\n\r\n".utf8))!.upperBound
                let leftover = [UInt8](buf[headerEnd...].dropFirst(request.body.count))
                self.route(request, conn: conn, leftover: leftover)
            } else if done || error != nil || buf.count > 64 * 1024 {
                conn.cancel()
            } else {
                self.readRequest(conn, buffer: buf)
            }
        }
    }

    private func route(_ req: HTTPRequest, conn: NWConnection, leftover: [UInt8]) {
        let path = String(req.path.split(separator: "?", maxSplits: 1).first ?? "")
        let host = req.headers["host"] ?? ""
        guard req.method == "GET" else { return respond(conn, status: "405 Method Not Allowed") }

        if path == "/ws" {
            // Another site open in the same browser must not be able to reach the sessions. The pages of
            // the person's other machines may, once allowed in Settings (read now: no restart needed).
            if let origin = req.headers["origin"], URL(string: origin)?.hostPort != host,
               WebConfig.load()?.allows(origin: origin) != true {
                return respond(conn, status: "403 Forbidden")
            }
            guard req.headers["upgrade"]?.lowercased() == "websocket", let key = req.headers["sec-websocket-key"] else {
                return respond(conn, status: "400 Bad Request")
            }
            let accept = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
            let head = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
            conn.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
            let bridge = WebBridge(conn: conn, queue: queue, server: self, origin: req.headers["origin"])
            bridges[ObjectIdentifier(bridge)] = bridge
            bridge.onClose = { [weak self, weak bridge] in
                guard let self, let bridge else { return }
                self.bridges[ObjectIdentifier(bridge)] = nil
            }
            bridge.start(leftover: leftover)
            return
        }

        guard let file = Self.files[path],
              let body = try? Data(contentsOf: webRoot.appendingPathComponent(file.name)) else {
            return respond(conn, status: "404 Not Found")
        }
        // The page may connect to other machines: only the browser knows which ones were added.
        let headers = [
            "Content-Type: \(file.type)",
            "Cache-Control: no-cache",
            "X-Content-Type-Options: nosniff",
            "X-Frame-Options: DENY",
            "Referrer-Policy: no-referrer",
            "Content-Security-Policy: default-src 'self'; connect-src 'self' ws: wss:; style-src 'self' 'unsafe-inline'; img-src 'self' data:",
        ]
        respond(conn, status: "200 OK", headers: headers, body: body)
    }

    private func respond(_ conn: NWConnection, status: String, headers: [String] = [], body: Data = Data()) {
        var head = "HTTP/1.1 \(status)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        for h in headers { head += h + "\r\n" }
        var data = Data((head + "\r\n").utf8)
        data.append(body)
        conn.send(content: data, completion: .contentProcessed { _ in conn.cancel() })
    }

    // MARK: Auth

    /// Constant-time compare, and a global brake on guessing.
    func checkToken(_ token: String, from endpoint: NWEndpoint) -> Bool {
        let now = Date()
        failedLogins.removeAll { now.timeIntervalSince($0) > 60 }
        let a = Array(token.utf8), b = Array(config.token.utf8)
        var diff = a.count ^ b.count
        for i in 0..<min(a.count, b.count) { diff |= Int(a[i] ^ b[i]) }
        if diff == 0 && failedLogins.count < 20 { return true }
        failedLogins.append(now)
        log("rejected token from \(endpoint)")
        return false
    }

    var password: String { config.token }

    /// A passkey that did not check out counts as a wrong password.
    func rejectedPasskey(_ error: Error, from endpoint: NWEndpoint) {
        failedLogins.append(Date())
        log("rejected passkey from \(endpoint): \(error)")
    }

    /// The first passkey signs out the browsers that came in without one.
    func closeOthers(_ mine: WebBridge) {
        for bridge in Array(bridges.values) where bridge !== mine { bridge.close(code: 4001, reason: "signed out") }
    }

    /// What the page needs from the app's state file: names, projects, presets and stopped sessions.
    /// The daemon only knows the sessions that are running.
    func catalog() -> [String: Any] {
        let state = AppStateFile.load()
        return [
            // What the page calls this machine when it shows several.
            "machine": SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "",
            "voice": voiceSummary(VoiceConfig.load()),
            // Docker sandboxes, only where sbx is installed.
            "sbx": Sandbox.available,
            // The page may add projects and delete saved sessions (the app applies it: WebChanges).
            "manage": true,
            // And create workspaces and move projects between them.
            "spaces": true,
            "passkeys": true,
            // Shells in no project start here.
            "home": NSHomeDirectory(),
            "workspaces": (state.workspaces ?? []).map { ["id": $0.id.uuidString, "name": $0.name ?? "", "color": $0.color ?? "blue", "symbol": $0.symbol ?? ""] },
            "projects": (state.projects ?? []).map {
                // The folder: a scheduled task names its project by it.
                ["id": $0.id.uuidString, "name": $0.name ?? "", "workspaceID": $0.workspaceID?.uuidString ?? "", "path": $0.path ?? ""]
            },
            "presets": state.presetList.map { ["id": $0.id, "label": $0.label, "command": $0.command] },
            "sessions": (state.sessions ?? []).filter { $0.archived != true }.map { s -> [String: Any] in
                [
                    "id": s.id.uuidString,
                    "projectID": s.projectID?.uuidString ?? "",
                    "title": s.title ?? "",
                    "command": s.command ?? "",
                    "createdAt": s.createdAt?.timeIntervalSinceReferenceDate ?? 0,
                    "parentID": s.parentID?.uuidString ?? "",
                    "pinned": s.pinned == true,
                    "sandbox": s.sandbox ?? "",
                    "resumable": AgentResume.command(for: s.command ?? "", agentSessionID: s.agentSessionID) != nil,
                ]
            },
        ]
    }

    /// Dictation as the page sees it: whether there is a key, never the key. `onMac` only where the helper is.
    func voiceSummary(_ config: VoiceConfig) -> [String: Any] {
        var out: [String: Any] = ["hasKey": !config.key.isEmpty, "model": config.model, "language": config.language,
                                  "engine": config.currentEngine]
        guard localVoice.available else { return out }
        var model: [String: Any] = ["languages": LocalVoice.languages]
        switch localVoice.state {
        case .missing: model["state"] = "missing"
        case .downloading(let percent): model["state"] = "downloading"; model["progress"] = percent
        case .ready: model["state"] = "ready"
        case .failed(let why): model["state"] = "failed"; model["error"] = why
        }
        out["onMac"] = model
        // Empty until one is chosen: the page then goes by its own language.
        out["localLanguage"] = config.localLanguage ?? (LocalVoice.languages.contains(config.language) ? config.language : "")
        return out
    }

    func log(_ s: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) web: \(s)\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
}

/// One browser tab: WebSocket on one side, a private daemon connection on the other.
/// Each binary WebSocket message carries exactly one daemon frame in either direction.
final class WebBridge {
    private let conn: NWConnection
    private let queue: DispatchQueue
    private weak var server: WebServer?
    private var ws = WebSocketDecoder()
    private var authenticated = false
    /// Of the page, as the browser says it. Passkeys belong to its host.
    private let origin: String?
    /// The browser on the other side, when it signed in with a key of its own.
    private var deviceID: UUID?
    /// The password was right and the passkey is still to come.
    private var awaitingPasskey: (challenge: String, name: String?)?
    private var newPasskeyChallenge: String?
    private var closed = false
    private var daemonFD: Int32 = -1
    private var daemonSource: DispatchSourceRead?
    private var daemonWriter: SocketWriter?
    private var daemonDecoder = FrameDecoder()
    /// Bytes handed to the network but not yet sent; a tab that stops reading is dropped.
    private var unsent = 0
    private static let maxUnsent = 16 * 1024 * 1024
    var onClose: (() -> Void)?

    init(conn: NWConnection, queue: DispatchQueue, server: WebServer, origin: String?) {
        self.origin = origin
        self.conn = conn
        self.queue = queue
        self.server = server
    }

    func start(leftover: [UInt8]) {
        consume(leftover)
        receive()
        // Nobody gets to hold a socket open without logging in.
        queue.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, !self.authenticated, self.awaitingPasskey == nil else { return }
            self.close(code: 4001, reason: "auth timeout")
        }
    }

    // MARK: Signing in

    /// A short wait makes guessing slower without tying up anything.
    private func refuse() {
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.close(code: 4001, reason: "unauthorized") }
    }

    private func signIn(_ type: String, _ obj: [String: Any], server: WebServer) {
        if type == "assert" { return checkPasskey(obj, server: server) }
        guard type == "auth", awaitingPasskey == nil else { return refuse() }
        let auth = WebAuth.load()
        if let key = obj["device"] as? String {
            guard let device = auth.device(for: key, password: server.password) else {
                server.log("rejected device key from \(conn.endpoint)")
                return refuse()
            }
            deviceID = device.id
            WebAuth.update { $0.seen(device.id) }
            return enter(server)
        }
        guard let token = obj["token"] as? String, server.checkToken(token, from: conn.endpoint) else { return refuse() }
        // Pages of older versions (other machines') keep the password and know nothing of passkeys.
        let modern = obj["wantDevice"] as? Bool == true
        let name = obj["name"] as? String
        guard auth.requiresPasskey else {
            guard modern else { return enter(server) }
            return issueDevice(name: name, passkeyID: nil, server: server)
        }
        guard modern else { return refuse() }
        if auth.damaged {
            server.log("web-auth.json cannot be read: nobody can sign in until it is reset in Settings → Web")
            return close(code: 4003, reason: "damaged")
        }
        var open = false
        WebAuth.update {
            open = $0.openUntil.map { $0 > Date() } ?? false
            $0.openUntil = nil
        }
        if open { return issueDevice(name: name, passkeyID: nil, server: server) }
        let here = origin.flatMap(WebAuthn.rpID)
        let usable = auth.passkeys.filter { $0.rpID == here }
        guard let here, !usable.isEmpty else {
            return close(code: 4003, reason: Array(Set(auth.passkeys.map(\.rpID))).sorted().joined(separator: ", "))
        }
        let challenge = WebAuthn.newChallenge()
        awaitingPasskey = (challenge, name)
        queue.asyncAfter(deadline: .now() + 120) { [weak self] in
            guard let self, !self.authenticated else { return }
            self.close(code: 4002, reason: "passkey timeout")
        }
        sendJSON(["type": "passkey", "challenge": challenge, "rpID": here, "ids": usable.map(\.id)])
    }

    private func checkPasskey(_ obj: [String: Any], server: WebServer) {
        guard let (challenge, name) = awaitingPasskey else { return refuse() }
        // One try for each challenge.
        awaitingPasskey = nil
        do {
            guard let origin, let passkey = WebAuth.load().passkeys.first(where: { $0.id == obj["id"] as? String }),
                  let client = WebAuthn.decode(obj["clientData"] as? String), let data = WebAuthn.decode(obj["authData"] as? String),
                  let signature = WebAuthn.decode(obj["signature"] as? String) else { throw WebAuthn.Failure.client }
            let count = try WebAuthn.verify(passkey, clientData: client, authData: data, signature: signature,
                                            challenge: challenge, origin: origin)
            issueDevice(name: name, passkeyID: passkey.id, server: server) { auth in
                // Removed on the Mac while the person was signing.
                guard let i = auth.passkeys.firstIndex(where: { $0.id == passkey.id }) else { return false }
                auth.passkeys[i].signCount = count
                auth.passkeys[i].lastUsed = Date()
                return true
            }
        } catch {
            server.rejectedPasskey(error, from: conn.endpoint)
            refuse()
        }
    }

    private func issueDevice(name: String?, passkeyID: String?, server: WebServer, _ also: (inout WebAuth) -> Bool = { _ in true }) {
        var key: String?
        let saved = WebAuth.update { auth in
            guard also(&auth) else { return }
            key = auth.issue(name: name, password: server.password, passkeyID: passkeyID)
        }
        guard saved, let key else { return refuse() }
        deviceID = key.split(separator: ".").first.flatMap { UUID(uuidString: String($0)) }
        server.log("signed in \(WebAuth.cleanName(name)) from \(conn.endpoint)\(passkeyID == nil ? "" : " with a passkey")")
        enter(server, key: key)
    }

    private func enter(_ server: WebServer, key: String? = nil) {
        authenticated = true
        awaitingPasskey = nil
        ws.maxMessage = WebSocketDecoder.maxAuthenticated
        guard connectDaemon() else { return close(code: 1011, reason: "session host unavailable") }
        var ready: [String: Any] = ["type": "ready", "catalog": server.catalog()]
        ready["device"] = key
        sendJSON(ready)
    }

    /// What the page shows about its own security. Removing things is for the Mac.
    private func sendSecurity(error: String? = nil) {
        let auth = WebAuth.load(), here = origin.flatMap(WebAuthn.rpID)
        var out: [String: Any] = ["type": "security", "passkeys": auth.passkeys.map {
            ["name": $0.name, "host": $0.rpID, "here": $0.rpID == here, "created": $0.createdAt.timeIntervalSince1970]
        }]
        out["error"] = error
        sendJSON(out)
    }

    private func addPasskey(_ obj: [String: Any], server: WebServer) {
        guard let challenge = newPasskeyChallenge, let origin, let client = WebAuthn.decode(obj["clientData"] as? String),
              let data = WebAuthn.decode(obj["authData"] as? String) else { return sendSecurity(error: "invalid") }
        newPasskeyChallenge = nil
        do {
            let passkey = try WebAuthn.register(clientData: client, authData: data, challenge: challenge, origin: origin,
                                                name: obj["name"] as? String)
            var first = false, added = false
            let saved = WebAuth.update { auth in
                // Without a key of its own this browser would be signed out by what it just did.
                guard auth.devices.contains(where: { $0.id == deviceID }),
                      !auth.passkeys.contains(where: { $0.id == passkey.id }) else { return }
                first = auth.passkeys.isEmpty
                added = true
                auth.add(passkey, from: deviceID)
            }
            guard saved, added else { return sendSecurity(error: "invalid") }
            server.log("passkey added for \(passkey.rpID) from \(conn.endpoint)")
            if first { server.closeOthers(self) }
            sendSecurity()
        } catch {
            server.log("passkey not added: \(error)")
            sendSecurity(error: "invalid")
        }
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self, !self.closed else { return }
            if let data { self.consume([UInt8](data)) }
            if done || error != nil { self.close() } else if !self.closed { self.receive() }
        }
    }

    private func consume(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        do {
            for message in try ws.append(bytes) where !closed { handle(message) }
        } catch {
            close(code: 1002, reason: "protocol error")
        }
    }

    private func handle(_ m: WebSocketMessage) {
        switch m.opcode {
        case .close:
            close(code: 1000)
        case .ping:
            send(.pong, m.payload)
        case .pong:
            break
        case .text:
            guard let obj = try? JSONSerialization.jsonObject(with: Data(m.payload)) as? [String: Any],
                  let type = obj["type"] as? String else { return close(code: 1003, reason: "bad message") }
            guard let server else { return close() }
            if !authenticated {
                signIn(type, obj, server: server)
            } else {
                handleCommand(type, obj, server: server)
            }
        case .binary:
            guard authenticated else { return close(code: 4001, reason: "unauthorized") }
            forwardToDaemon(m.payload)
        }
    }

    /// Starting sessions goes through here instead of the daemon's `create`: the browser names a saved
    /// session or a preset, and the command and folder come from the app's state, never from the page.
    private func handleCommand(_ type: String, _ obj: [String: Any], server: WebServer) {
        let cols = obj["cols"] as? Int ?? 120
        let rows = obj["rows"] as? Int ?? 32
        switch type {
        case "security":
            sendSecurity()
        case "passkeyStart":
            guard let here = origin.flatMap(WebAuthn.rpID) else { return sendSecurity(error: "invalid") }
            let challenge = WebAuthn.newChallenge()
            newPasskeyChallenge = challenge
            sendJSON(["type": "passkeyOptions", "challenge": challenge, "rpID": here,
                      "exclude": WebAuth.load().passkeys.filter { $0.rpID == here }.map(\.id)])
        case "passkeyAdd":
            addPasskey(obj, server: server)
        case "signOut":
            // The key the browser had is useless from now on, wherever a copy of it may be.
            if let deviceID { WebAuth.update { $0.devices.removeAll { $0.id == deviceID } } }
            close(code: 1000)
        case "catalog":
            sendJSON(["type": "catalog", "catalog": server.catalog()])
        case "start":
            let state = AppStateFile.load()
            guard let id = (obj["id"] as? String).flatMap(UUID.init(uuidString:)),
                  let s = state.sessions?.first(where: { $0.id == id }) else {
                return sendJSON(["type": "started", "error": "unknown session"])
            }
            let command = obj["resume"] as? Bool == true
                ? AgentResume.command(for: s.command ?? "", agentSessionID: s.agentSessionID)
                : s.command ?? ""
            let cwd = s.worktreePath ?? state.project(s.projectID)?.path ?? NSHomeDirectory()
            if s.sandbox != nil || Sandbox.legacyAgent(command: s.command ?? "") != nil {
                return startInSandbox(s, cwd: cwd, state: state, cols: cols, rows: rows)
            }
            guard let command else { return sendJSON(["type": "started", "id": id.uuidString, "error": "nothing to resume"]) }
            create(id: id, command: command, cwd: cwd, cols: cols, rows: rows)
        case "new":
            let state = AppStateFile.load()
            if let agent = obj["sandbox"] as? String {
                guard Sandbox.available, Sandbox.agents.contains(agent),
                      let project = state.project((obj["projectID"] as? String).flatMap(UUID.init(uuidString:))),
                      let path = project.path else {
                    return sendJSON(["type": "started", "error": "sandboxes are not available"])
                }
                // Nothing is saved here: the app owns state.json and adopts the session from the daemon,
                // which keeps its sandbox name.
                let id = UUID()
                let name = Sandbox.defaultName(folder: path, session: id)
                let command = Sandbox.createCommand(name: name, agent: agent, bridgeTly: Sandbox.bridgeLoader(tlyPath: selfPath))
                return create(id: id, command: command, cwd: path, cols: cols, rows: rows, sandbox: name, title: Self.title(agent: agent))
            }
            if obj["home"] as? Bool == true {
                return create(id: UUID(), command: "", cwd: NSHomeDirectory(), cols: cols, rows: rows)
            }
            guard let project = state.project((obj["projectID"] as? String).flatMap(UUID.init(uuidString:))),
                  let preset = state.presetList.first(where: { $0.id == obj["presetID"] as? String }) else {
                return sendJSON(["type": "started", "error": "unknown project or preset"])
            }
            create(id: UUID(), command: preset.command, cwd: project.path ?? NSHomeDirectory(), cols: cols, rows: rows)
        case "mcp", "mcpSet":
            mcp(obj, set: type == "mcpSet")
        case "sandboxes", "sandboxOpen", "sandboxStop", "sandboxRemove":
            guard Sandbox.available else { return sendJSON(["type": "sandboxes", "error": "sandboxes are not available"]) }
            sandboxes(type, obj, cols: cols, rows: rows)
        case "addProject":
            addProject(obj, server: server)
        case "addWorkspace":
            addWorkspace(obj, server: server)
        case "moveProject":
            moveProject(obj, server: server)
        case "deleteSession":
            deleteSession(obj, server: server)
        case "restartHost":
            requestRestart(cols: cols, rows: rows)
        case "voice", "voiceSet":
            voice(obj, set: type == "voiceSet", server: server)
        case "voiceDownload":
            server.localVoice.startDownload()
        case "transcribe":
            transcribe(obj, server: server)
        case "listDirs":
            let typed = obj["path"] as? String ?? ""
            sendJSON(["type": "dirs", "path": typed, "dirs": Self.folders(matching: typed)])
        default:
            break
        }
    }

    /// Folders that complete a path being typed, written the way it was typed (`~` kept).
    /// No more than a shell on the same Mac already shows.
    static func folders(matching typed: String, limit: Int = 40) -> [String] {
        guard typed.hasPrefix("/") || typed.hasPrefix("~") else { return [] }
        let cut = typed.lastIndex(of: "/").map { typed.index(after: $0) } ?? typed.endIndex
        let shown = cut == typed.endIndex && !typed.hasSuffix("/") ? typed + "/" : String(typed[..<cut])
        let prefix = cut == typed.endIndex ? "" : String(typed[cut...]).lowercased()
        let dir = (shown as NSString).expandingTildeInPath
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        var found: [String] = []
        for name in names.sorted(by: { $0.lowercased() < $1.lowercased() }) {
            guard name.lowercased().hasPrefix(prefix), prefix.hasPrefix(".") || !name.hasPrefix(".") else { continue }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: dir + "/" + name, isDirectory: &isDir), isDir.boolValue else { continue }
            found.append(shown + name)
            if found.count == limit { break }
        }
        return found
    }

    /// The app owns state.json, so the project is noted in `WebChanges` and the app adds it.
    private func addProject(_ obj: [String: Any], server: WebServer) {
        let typed = (obj["path"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        // A relative path would land wherever this process happens to run.
        guard typed.hasPrefix("/") || typed.hasPrefix("~") else {
            return sendJSON(["type": "projectAdded", "error": "Use a full path, or one that starts with ~"])
        }
        // Tidied by hand: Foundation's standardizing drops `/private` only once the folder exists, so
        // the same folder would get two names (before and after creating it).
        var parts: [Substring] = []
        for part in (typed as NSString).expandingTildeInPath.split(separator: "/") where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        let path = "/" + parts.joined(separator: "/")
        var isDir: ObjCBool = false
        if !FileManager.default.fileExists(atPath: path, isDirectory: &isDir) {
            // The page asks before sending `create`.
            guard obj["create"] as? Bool == true else {
                return sendJSON(["type": "projectAdded", "missing": true, "path": path, "error": "Not a folder on this Mac: \(path)"])
            }
            do {
                try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            } catch {
                return sendJSON(["type": "projectAdded", "error": "Could not create \(path): \(error.localizedDescription)"])
            }
            server.log("folder created: \(path)")
        } else if !isDir.boolValue {
            return sendJSON(["type": "projectAdded", "error": "Not a folder on this Mac: \(path)"])
        }
        let name = (obj["name"] as? String).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0.trimmingCharacters(in: .whitespaces) }
        let state = AppStateFile.load()
        if !(state.projects ?? []).contains(where: { $0.path == path }) {
            let workspace = (obj["workspaceID"] as? String).flatMap(UUID.init(uuidString:))
                .flatMap { id in state.workspaces?.contains { $0.id == id } == true ? id : nil }
            WebChanges.update { $0.projects = ($0.projects ?? []) + [WebChanges.NewProject(path: path, name: name, workspaceID: workspace)] }
            server.log("project added: \(path)")
        }
        sendJSON(["type": "projectAdded"])
        sendJSON(["type": "catalog", "catalog": server.catalog()])
    }

    /// Also a note for the app. Symbol and color are names from the app's lists, which checks them.
    private func addWorkspace(_ obj: [String: Any], server: WebServer) {
        let name = String((obj["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !name.isEmpty else { return sendJSON(["type": "workspaceAdded", "error": "A workspace needs a name"]) }
        func word(_ key: String) -> String? { (obj[key] as? String).map { String($0.prefix(40)) } }
        let workspace = WebChanges.NewWorkspace(name: name, symbol: word("symbol"), color: word("color"))
        WebChanges.update { $0.workspaces = ($0.workspaces ?? []) + [workspace] }
        server.log("workspace added: \(workspace.id.uuidString)")
        // The catalog first: the page goes to the new workspace when it reads the reply.
        sendJSON(["type": "catalog", "catalog": server.catalog()])
        sendJSON(["type": "workspaceAdded", "id": workspace.id.uuidString])
    }

    private func moveProject(_ obj: [String: Any], server: WebServer) {
        let state = AppStateFile.load()
        guard let project = state.project((obj["id"] as? String).flatMap(UUID.init(uuidString:))),
              let target = (obj["workspaceID"] as? String).flatMap(UUID.init(uuidString:)),
              state.workspaces?.contains(where: { $0.id == target }) == true else {
            return sendJSON(["type": "failed", "error": "unknown project or workspace"])
        }
        WebChanges.update {
            $0.moves = ($0.moves ?? []).filter { $0.projectID != project.id } + [WebChanges.Move(projectID: project.id, workspaceID: target)]
        }
        server.log("project moved: \(project.id.uuidString)")
        sendJSON(["type": "catalog", "catalog": server.catalog()])
    }

    /// Only a session the app has saved. The host ends its process now; the app forgets it (and, as
    /// when it is deleted there, its workers) when it reads `WebChanges`.
    private func deleteSession(_ obj: [String: Any], server: WebServer) {
        guard let id = (obj["id"] as? String).flatMap(UUID.init(uuidString:)),
              AppStateFile.load().sessions?.contains(where: { $0.id == id }) == true else {
            return sendJSON(["type": "failed", "error": "unknown session"])
        }
        WebChanges.update { $0.deleted = ($0.deleted ?? []) + [id] }
        daemonWriter?.send(Frame.json(Message(type: "remove", reqID: nextInternalID, id: id)))
        nextInternalID -= 1
        server.log("session deleted: \(id.uuidString)")
        sendJSON(["type": "catalog", "catalog": server.catalog()])
    }

    /// Lists the MCP servers Claude Code starts in a saved session's folder and, for `mcpSet`,
    /// switches one for that project. The folder comes from the app's state and the name must be
    /// one of the listed servers: the page cannot point this at another folder or write other names.
    private func mcp(_ obj: [String: Any], set: Bool) {
        let state = AppStateFile.load()
        let rawID = obj["id"] as? String ?? ""
        guard let id = UUID(uuidString: rawID), let s = state.sessions?.first(where: { $0.id == id }),
              ClaudeMCP.isClaude(s.command ?? "") else {
            return sendJSON(["type": "mcp", "id": rawID, "error": "unknown"])
        }
        let cwd = s.worktreePath ?? state.project(s.projectID)?.path ?? NSHomeDirectory()
        let name = obj["name"] as? String, enabled = obj["enabled"] as? Bool
        // Reads Claude Code's state, runs git and may wait for its lock: not on the connection's queue.
        DispatchQueue.global().async { [weak self] in
            ClaudeMCP.applyDefaults(for: cwd)
            var reply: [String: Any] = ["type": "mcp", "id": rawID]
            if set {
                if let name, let enabled, ClaudeMCP.servers(for: cwd).contains(where: { $0.name == name }) {
                    do {
                        try ClaudeMCP.setEnabled(name, enabled, for: cwd)
                        reply["changed"] = true
                    } catch ClaudeMCP.Failure.busy {
                        reply["error"] = "busy"
                    } catch {
                        reply["error"] = "invalid"
                    }
                } else {
                    reply["error"] = "unknown"
                }
            }
            reply["servers"] = ClaudeMCP.servers(for: cwd).map { server -> [String: Any] in
                var item: [String: Any] = ["name": server.name, "label": server.label, "enabled": server.enabled]
                switch server.source {
                case .user: item["source"] = "user"
                case .local: item["source"] = "local"
                case .project: item["source"] = "project"
                case .plugin(let plugin):
                    item["source"] = "plugin"
                    item["plugin"] = plugin
                }
                return item
            }
            let message = reply
            guard let self else { return }
            self.queue.async { self.sendJSON(message) }
        }
    }

    // MARK: Dictation

    /// The dictation settings and the models to pick from. The key itself never goes to the page.
    private func voice(_ obj: [String: Any], set: Bool, server: WebServer) {
        var config = VoiceConfig.load()
        var problem: String?
        if set {
            if let key = obj["key"] as? String { config.key = key.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let model = obj["model"] as? String, !model.isEmpty, model.count <= 200 { config.model = model }
            if let language = obj["language"] as? String, language.count <= 8 { config.language = language }
            if let engine = obj["engine"] as? String, ["openrouter", "local"].contains(engine) { config.engine = engine }
            if let language = obj["localLanguage"] as? String, LocalVoice.languages.contains(language) { config.localLanguage = language }
            do { try config.save() } catch { problem = error.localizedDescription }
        }
        var reply = server.voiceSummary(config)
        reply["type"] = "voice"
        if set { reply["saved"] = problem == nil }
        if let problem { reply["error"] = problem }
        // Saving does not need the list again.
        guard !set else { return sendJSON(reply) }
        Task { [weak self] in
            var message: [String: Any] = [:]
            do {
                message["models"] = try await OpenRouter.models().map { ["id": $0.id, "name": $0.name] }
            } catch {
                message["modelsError"] = error.localizedDescription
            }
            let found = message
            guard let self else { return }
            self.queue.async {
                // Settings as they are now: they may have changed while the list was on its way.
                guard let server = self.server else { return }
                self.sendJSON(server.voiceSummary(VoiceConfig.load()).merging(found) { $1 }.merging(["type": "voice"]) { $1 })
            }
        }
    }

    /// The local model is arriving, has arrived or has failed.
    func voiceChanged(_ summary: [String: Any]) {
        guard authenticated, !closed else { return }
        sendJSON(summary.merging(["type": "voice"]) { $1 })
    }

    /// What the page recorded, to text. The page types it: here it only passes through, and neither the
    /// audio nor the words are written anywhere. The engine is the one the page showed while recording, and
    /// one never stands in for the other: audio meant to stay on this Mac must not reach OpenRouter.
    private func transcribe(_ obj: [String: Any], server: WebServer) {
        let request = obj["request"] as? Int ?? 0
        let config = VoiceConfig.load()
        let engine = obj["engine"] as? String ?? config.currentEngine
        func refuse(_ error: String, _ more: [String: Any] = [:]) {
            sendJSON(["type": "transcript", "request": request, "error": error].merging(more) { $1 })
        }
        guard let wav = obj["wav"] as? String, !wav.isEmpty else { return refuse("no audio") }
        let name: String
        let work: @Sendable () async throws -> OpenRouter.Transcript
        switch engine {
        case "openrouter":
            guard !config.key.isEmpty else { return refuse("no OpenRouter key", ["noKey": true]) }
            name = config.model
            work = { try await OpenRouter.transcribe(wav: wav, config: config) }
        case "local":
            let voice = server.localVoice
            switch voice.state {
            case .ready, .downloading: break
            case .missing, .failed: return refuse("the \(LocalVoice.engineName) model is not downloaded", ["noModel": true])
            }
            guard let language = obj["language"] as? String ?? config.localLanguage, LocalVoice.languages.contains(language) else {
                return refuse("\(LocalVoice.engineName) does not know that language")
            }
            guard let audio = Data(base64Encoded: wav) else { return refuse("bad audio") }
            name = LocalVoice.engineName
            work = { try await voice.transcribe(wav: audio, language: language) }
        default:
            return refuse("unknown engine")
        }
        Task { [weak self] in
            let started = Date()
            var message: [String: Any] = ["type": "transcript", "request": request, "model": name]
            var note = "transcribed with \(name)"
            do {
                let result = try await work()
                message["text"] = result.text
                message["took"] = Date().timeIntervalSince(started)
                if let seconds = result.seconds { message["seconds"] = seconds }
                if let cost = result.cost { message["cost"] = cost }
            } catch {
                message["error"] = error.localizedDescription
                if (error as? OpenRouter.Failure)?.status == 401 { message["noKey"] = true }
                note = "transcription with \(name) failed: \(error.localizedDescription)"
            }
            let done = message, line = note
            guard let self else { return }
            self.queue.async {
                self.server?.log(line)
                self.sendJSON(done)
            }
        }
    }

    private static func title(agent: String?) -> String? {
        guard let agent, !agent.isEmpty else { return nil }
        return agent.prefix(1).uppercased() + agent.dropFirst()
    }

    /// A saved session that goes into a sandbox: back into its own, never a new one. Its sandbox may be
    /// gone, or (a session from before sandboxes were tracked) not known yet: sbx is asked off this queue.
    private func startInSandbox(_ s: AppStateFile.Session, cwd: String, state: AppStateFile, cols: Int, rows: Int) {
        let taken = Set((state.sessions ?? []).filter { $0.id != s.id }.compactMap(\.sandbox))
        DispatchQueue.global().async { [weak self] in
            let found = Result { try Sandbox.reopenName(sandbox: s.sandbox, command: s.command ?? "", folder: cwd, taken: taken) }
            let loader = Sandbox.bridgeLoader(tlyPath: selfPath)
            guard let self else { return }
            self.queue.async {
                switch found {
                case .failure(let error):
                    self.sendJSON(["type": "started", "id": s.id.uuidString, "error": error.localizedDescription])
                case .success(let name?):
                    // The daemon keeps the name; the app learns it from there (also for an adopted older session).
                    self.create(id: s.id, command: Sandbox.reopenCommand(name: name, bridgeTly: loader), cwd: cwd,
                                cols: cols, rows: rows, sandbox: name)
                case .success(nil):
                    self.create(id: s.id, command: s.command ?? "", cwd: cwd, cols: cols, rows: rows)
                }
            }
        }
    }

    /// Lists a project's sandboxes and, for the other commands, opens, stops or removes one of them.
    /// The name must be in that list: the page cannot reach a sandbox outside the projects.
    private func sandboxes(_ type: String, _ obj: [String: Any], cols: Int, rows: Int) {
        let rawProject = obj["projectID"] as? String ?? ""
        let wanted = obj["name"] as? String
        guard let projectID = UUID(uuidString: rawProject) else { return sendJSON(["type": "sandboxes", "error": "unknown project"]) }
        // sbx talks to its own service and may take seconds, and the daemon is asked with a blocking
        // connection: not on the connection's queue.
        DispatchQueue.global().async { [weak self] in
            var reply: [String: Any] = ["type": "sandboxes", "projectID": rawProject]
            var open: (box: ProjectSandbox, cwd: String)?
            do {
                let mine = { try ProjectSandbox.list(in: projectID) }
                var list = try mine()
                if type != "sandboxes" {
                    guard let target = list.first(where: { $0.info.name == wanted }) else { throw Sandbox.Failure(message: "unknown sandbox") }
                    switch type {
                    case "sandboxStop": try Sandbox.stop(target.info.name)
                    case "sandboxRemove": try Sandbox.remove(target.info.name)
                    default: open = (target, target.folder)
                    }
                    if open == nil { list = try mine() }
                }
                reply["list"] = list.map { s -> [String: Any] in
                    ["name": s.info.name, "agent": s.info.agent ?? "", "status": s.info.status ?? "",
                     "sessionID": s.sessionID?.uuidString ?? ""]
                }
            } catch {
                reply["error"] = error.localizedDescription
            }
            let message = reply, target = open
            let loader = target == nil ? nil : Sandbox.bridgeLoader(tlyPath: selfPath)
            guard let self else { return }
            self.queue.async {
                guard let target else { return self.sendJSON(message) }
                // No session shows this sandbox (it was deleted, or the sandbox was made by hand): a new one.
                guard target.box.sessionID == nil else {
                    return self.sendJSON(["type": "started", "error": "this sandbox already has a session"])
                }
                let name = target.box.info.name
                self.create(id: UUID(), command: Sandbox.reopenCommand(name: name, bridgeTly: loader), cwd: target.cwd,
                            cols: cols, rows: rows, sandbox: name, title: Self.title(agent: target.box.info.agent) ?? name)
            }
        }
    }

    // MARK: Restarting the session host

    /// What the host was running, to start it again afterwards.
    private struct Resumable { var info: SessionInfo; var command: String }
    private var restarting = false
    private var resumeAfterRestart: [Resumable] = []
    private var restartSize = (cols: 120, rows: 32)
    private var internalReplies: [Int: (Message) -> Void] = [:]
    private var quietCreates: Set<Int> = []

    /// The way to load a new `tly` after an update when nobody is at the Mac. The app does it when it
    /// runs (it also has to reconnect, and replaces this bridge): it gets a moment to take the note.
    private func requestRestart(cols: Int, rows: Int) {
        guard !restarting else { return }
        restartSize = (cols, rows)
        WebChanges.update { $0.restartAt = Date() }
        queue.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, !self.closed else { return }
            guard WebChanges.takeRestart() else {
                return self.sendJSON(["type": "restarting", "by": "app"])
            }
            self.restartHost()
        }
    }

    /// Asks the host what runs, shuts it down, starts the one next to this binary and resumes the agents
    /// that have a conversation to go back to. The rest stay stopped, as when the app does it.
    private func restartHost() {
        restarting = true
        server?.log("restarting the session host")
        internalReplies[nextInternalID] = { [weak self] reply in
            guard let self else { return }
            self.resumeAfterRestart = (reply.sessions ?? []).filter { $0.running && $0.sandbox == nil }
                .sorted { $0.createdAt < $1.createdAt }  // a lead before its workers
                .compactMap { info in
                    AgentResume.command(for: info.command, agentSessionID: info.agentSessionID).map { Resumable(info: info, command: $0) }
                }
            let stopped = (reply.sessions ?? []).filter(\.running).count
            self.internalReplies[self.nextInternalID] = { _ in }
            self.daemonWriter?.send(Frame.json(Message(type: "shutdown", reqID: self.nextInternalID)))
            self.nextInternalID -= 1
            // The host closes the connection as it exits. One that never does is hung: only the app,
            // which knows its pid, replaces that one.
            self.queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, self.restarting else { return }
                self.restarting = false
                self.sendJSON(["type": "restarted", "error": "the session host did not shut down"])
            }
            self.sendJSON(["type": "restarting", "stopped": stopped])
        }
        daemonWriter?.send(Frame.json(Message(type: "list", reqID: nextInternalID)))
        nextInternalID -= 1
    }

    /// The old host is gone: connect again (which starts a new one) and bring the agents back.
    private func hostRestarted() {
        restarting = false
        daemonWriter?.cancel()
        daemonSource?.cancel()
        daemonDecoder = FrameDecoder()
        pendingCreates.removeAll()
        internalReplies.removeAll()
        guard connectDaemon() else {
            sendJSON(["type": "restarted", "error": "the session host did not start"])
            return close(code: 1011, reason: "session host unavailable")
        }
        for r in resumeAfterRestart {
            quietCreates.insert(nextInternalID)
            create(id: r.info.id, command: r.command, cwd: r.info.cwd, cols: restartSize.cols, rows: restartSize.rows,
                   title: r.info.title, parent: r.info.parent)
        }
        server?.log("session host restarted, resumed \(resumeAfterRestart.count)")
        // The page connects again from scratch: every session it had attached is a new process.
        sendJSON(["type": "restarted", "resumed": resumeAfterRestart.count])
        resumeAfterRestart = []
    }

    /// Bridge-made requests use negative ids so their replies are not forwarded to the page.
    private var nextInternalID = -1
    private var pendingCreates: [Int: UUID] = [:]

    private func create(id: UUID, command: String, cwd: String, cols: Int, rows: Int, sandbox: String? = nil, title: String? = nil,
                        parent: UUID? = nil) {
        var m = Message(type: "create", reqID: nextInternalID, id: id)
        m.parent = parent
        m.command = command
        m.cwd = cwd
        m.sandbox = sandbox
        m.title = title
        m.cols = max(2, min(cols, 1000))
        m.rows = max(1, min(rows, 1000))
        pendingCreates[nextInternalID] = id
        nextInternalID -= 1
        // Servers that are off by default, before the agent reads its settings. Short wait for
        // Claude Code's lock: a start must not hang on it.
        if ClaudeMCP.isClaude(command) { ClaudeMCP.applyDefaults(for: cwd, wait: 0.3) }
        server?.log("start \(command.isEmpty ? "shell" : command) in \(cwd)")
        daemonWriter?.send(Frame.json(m))
    }

    private func forwardToDaemon(_ bytes: [UInt8]) {
        var decoder = FrameDecoder()
        guard let frames = try? bytes.withUnsafeBytes({ try decoder.append($0) }),
              frames.count == 1, frames[0].payload.count + 5 == bytes.count else {
            return close(code: 1003, reason: "bad frame")
        }
        let frame = frames[0]
        switch frame.kind {
        case .input:
            break
        case .json:
            guard let msg = frame.message, WebServer.allowedRequests.contains(msg.type) else {
                server?.log("blocked request from browser: \(frame.message?.type ?? "?")")
                return
            }
            // An agent would be started there: the page names one of the projects, not any folder.
            if msg.type == "ideaAdd", let folder = msg.idea?.folder,
               !(AppStateFile.load().projects ?? []).contains(where: { $0.path == folder }) {
                server?.log("blocked idea from browser: not a project folder")
                return
            }
        case .output:
            return
        }
        daemonWriter?.send(bytes)
        if daemonWriter?.failed == true { close(code: 1011, reason: "session host closed") }
    }

    private func connectDaemon() -> Bool {
        guard let fd = try? DaemonLauncher.connect(tlyPath: selfPath) else { return false }
        UnixSocket.setNonBlocking(fd)
        daemonFD = fd
        daemonWriter = SocketWriter(fd: fd, queue: queue)
        let rs = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        rs.setEventHandler { [weak self] in self?.readDaemon() }
        rs.setCancelHandler { Darwin.close(fd) }
        daemonSource = rs
        rs.resume()
        return true
    }

    private func readDaemon() {
        var buf = [UInt8](repeating: 0, count: 65536)
        let n = buf.withUnsafeMutableBytes { read(daemonFD, $0.baseAddress, 65536) }
        if n > 0 {
            guard let frames = try? buf.withUnsafeBytes({ try daemonDecoder.append(UnsafeRawBufferPointer(rebasing: $0[0..<n])) }) else {
                return close(code: 1011, reason: "bad data from session host")
            }
            for f in frames {
                if f.kind == .json, let msg = f.message, let r = msg.reqID, r < 0 {
                    if let handler = internalReplies.removeValue(forKey: r) {
                        handler(msg)
                        continue
                    }
                    if let id = pendingCreates.removeValue(forKey: r) {
                        // Sessions brought back after a host restart start in the background.
                        if quietCreates.remove(r) == nil {
                            sendJSON(["type": "started", "id": id.uuidString, "error": msg.error ?? NSNull()])
                        }
                        continue
                    }
                }
                send(.binary, f.bytes)
            }
        } else if n == 0 || (errno != EAGAIN && errno != EINTR) {
            if restarting { return hostRestarted() }
            close(code: 1011, reason: "session host closed")
        }
    }

    private func sendJSON(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        send(.text, [UInt8](data))
    }

    private func send(_ opcode: WebSocketOpcode, _ payload: [UInt8]) {
        guard !closed else { return }
        let frame = WebSocketDecoder.encode(opcode, payload)
        unsent += frame.count
        if unsent > Self.maxUnsent { return close() }
        let count = frame.count
        conn.send(content: Data(frame), completion: .contentProcessed { [weak self] _ in self?.unsent -= count })
    }

    func close(code: UInt16? = nil, reason: String = "") {
        guard !closed else { return }
        if let code {
            let payload = [UInt8(code >> 8), UInt8(code & 0xff)] + Array(reason.utf8.prefix(100))
            conn.send(content: Data(WebSocketDecoder.encode(.close, payload)), completion: .contentProcessed { [conn] _ in conn.cancel() })
        } else {
            conn.cancel()
        }
        closed = true
        daemonWriter?.cancel()
        daemonWriter = nil
        daemonSource?.cancel()
        daemonSource = nil
        onClose?()
    }
}

enum WebSocketOpcode: UInt8 {
    case continuation = 0, text = 1, binary = 2, close = 8, ping = 9, pong = 10
}

struct WebSocketMessage {
    enum Kind { case text, binary, close, ping, pong }
    let opcode: Kind
    let payload: [UInt8]
}

/// RFC 6455 server side: clients must mask, messages may be fragmented, control frames may interleave.
struct WebSocketDecoder {
    private var buffer: [UInt8] = []
    private var fragments: [UInt8] = []
    private var fragmentOpcode: WebSocketOpcode?
    /// Raised once the page has logged in, for a dictation of three minutes (WAV in base64).
    /// Until the browser has signed in: a password or a passkey is small.
    var maxMessage = 64 * 1024
    static let maxAuthenticated = 10 * 1024 * 1024

    enum DecodeError: Error { case unmasked, oversized, badOpcode, badContinuation }

    mutating func append(_ bytes: [UInt8]) throws -> [WebSocketMessage] {
        buffer.append(contentsOf: bytes)
        var out: [WebSocketMessage] = []
        var start = 0
        while buffer.count - start >= 2 {
            let b0 = buffer[start], b1 = buffer[start + 1]
            guard b1 & 0x80 != 0 else { throw DecodeError.unmasked }
            guard let opcode = WebSocketOpcode(rawValue: b0 & 0x0f) else { throw DecodeError.badOpcode }
            let fin = b0 & 0x80 != 0
            var length = Int(b1 & 0x7f)
            var header = 2
            if length == 126 {
                guard buffer.count - start >= 4 else { break }
                length = Int(buffer[start + 2]) << 8 | Int(buffer[start + 3])
                header = 4
            } else if length == 127 {
                guard buffer.count - start >= 10 else { break }
                var l: UInt64 = 0
                for i in 2..<10 { l = l << 8 | UInt64(buffer[start + i]) }
                guard l <= UInt64(maxMessage) else { throw DecodeError.oversized }
                length = Int(l)
                header = 10
            }
            guard length <= maxMessage else { throw DecodeError.oversized }
            guard buffer.count - start >= header + 4 + length else { break }
            let mask = Array(buffer[(start + header)..<(start + header + 4)])
            let bodyStart = start + header + 4
            var payload = Array(buffer[bodyStart..<(bodyStart + length)])
            for i in 0..<payload.count { payload[i] ^= mask[i & 3] }
            start = bodyStart + length

            switch opcode {
            case .close: out.append(WebSocketMessage(opcode: .close, payload: payload))
            case .ping: out.append(WebSocketMessage(opcode: .ping, payload: payload))
            case .pong: out.append(WebSocketMessage(opcode: .pong, payload: payload))
            case .text, .binary, .continuation:
                if opcode == .continuation {
                    guard fragmentOpcode != nil else { throw DecodeError.badContinuation }
                } else {
                    guard fragmentOpcode == nil else { throw DecodeError.badContinuation }
                    fragmentOpcode = opcode
                    fragments = []
                }
                fragments.append(contentsOf: payload)
                guard fragments.count <= maxMessage else { throw DecodeError.oversized }
                if fin {
                    out.append(WebSocketMessage(opcode: fragmentOpcode == .text ? .text : .binary, payload: fragments))
                    fragments = []
                    fragmentOpcode = nil
                }
            }
        }
        buffer.removeFirst(start)
        return out
    }

    static func encode(_ opcode: WebSocketOpcode, _ payload: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0x80 | opcode.rawValue]
        let n = payload.count
        if n < 126 {
            out.append(UInt8(n))
        } else if n <= 0xffff {
            out += [126, UInt8(n >> 8), UInt8(n & 0xff)]
        } else {
            out.append(127)
            for shift in stride(from: 56, through: 0, by: -8) { out.append(UInt8((UInt64(n) >> UInt64(shift)) & 0xff)) }
        }
        out.reserveCapacity(out.count + n)
        out += payload
        return out
    }
}

private extension URL {
    /// "host:port" as a browser writes it in the Host header (port only when not the default).
    var hostPort: String? {
        guard let host else { return nil }
        return port.map { "\(host):\($0)" } ?? host
    }
}

/// A sandbox of a project: its workspace is the project's folder or the worktree of one of its saved
/// sessions. Others (made by hand somewhere else) are not Terminaly's to show.
struct ProjectSandbox {
    var info: Sandbox.Info
    /// Where a new session for it starts: the folder of the project it matched.
    var folder: String
    /// The saved session that shows it or, when the app has not saved it yet, a session the daemon has.
    var sessionID: UUID?

    /// Runs sbx and asks the daemon: not on the main thread or a serial queue.
    static func list(in projectID: UUID) throws -> [ProjectSandbox] {
        let state = AppStateFile.load()
        guard let project = state.project(projectID) else { throw Sandbox.Failure(message: "unknown project") }
        let boxes = try Sandbox.list()
        var owner: [String: (project: UUID, folder: String)] = [:]
        for p in state.projects ?? [] { if let path = p.path { owner[Sandbox.canonical(path)] = (p.id, path) } }
        for s in state.sessions ?? [] {
            if let path = s.worktreePath, let pid = s.projectID { owner[Sandbox.canonical(path)] = (pid, path) }
        }
        let live = (try? SyncConnection(fd: DaemonLauncher.connect(tlyPath: selfPath)).request(Message(type: "list")).sessions) ?? nil
        return boxes.compactMap { info in
            let saved = state.sessions?.first { $0.sandbox == info.name && $0.archived != true }
            let match = info.workspaces.compactMap { owner[Sandbox.canonical($0)] }.first
            guard (match?.project ?? saved?.projectID) == projectID else { return nil }
            let running = (live ?? []).filter { $0.sandbox == info.name }.sorted { $0.running && !$1.running }.first
            return ProjectSandbox(info: info, folder: match?.folder ?? project.path ?? NSHomeDirectory(),
                                  sessionID: saved?.id ?? running?.id)
        }
    }
}

/// The parts of the app's `state.json` the web needs. Read fresh on every request: the app owns
/// the file and rewrites it whenever something changes.
struct AppStateFile: Decodable {
    struct Workspace: Decodable { var id: UUID; var name: String?; var color: String?; var symbol: String? }
    struct Project: Decodable { var id: UUID; var name: String?; var path: String?; var workspaceID: UUID? }
    struct Preset: Decodable { var id: UUID; var label: String?; var command: String? }
    struct Session: Decodable {
        var id: UUID
        var projectID: UUID?
        var title: String?
        var command: String?
        var archived: Bool?
        var agentSessionID: String?
        var worktreePath: String?
        var createdAt: Date?
        var parentID: UUID?
        var pinned: Bool?
        /// The Docker sandbox (`sbx`) the session shows.
        var sandbox: String?
        var branch: String?
    }

    var workspaces: [Workspace]?
    var projects: [Project]?
    var presets: [Preset]?
    var sessions: [Session]?

    static func load() -> AppStateFile {
        let url = TerminalyPaths.stateDir.appendingPathComponent("state.json")
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(AppStateFile.self, from: data) else {
            return AppStateFile().merged(with: WebChanges.load())
        }
        return state.merged(with: WebChanges.load())
    }

    /// The state as it will be once the app has applied what the page asked for.
    func merged(with changes: WebChanges) -> AppStateFile {
        guard !changes.isEmpty else { return self }
        var state = self
        let gone = Set(changes.deleted ?? [])
        if !gone.isEmpty { state.sessions = state.sessions?.filter { !gone.contains($0.id) } }
        for w in changes.workspaces ?? [] where !(state.workspaces ?? []).contains(where: { $0.id == w.id }) {
            state.workspaces = (state.workspaces ?? []) + [Workspace(id: w.id, name: w.name, color: w.color, symbol: w.symbol)]
        }
        for p in changes.projects ?? [] where !(state.projects ?? []).contains(where: { $0.path == p.path }) {
            state.projects = (state.projects ?? []) + [Project(id: p.id, name: p.name ?? (p.path as NSString).lastPathComponent,
                                                               path: p.path, workspaceID: p.workspaceID ?? state.workspaces?.first?.id)]
        }
        for m in changes.moves ?? [] where state.workspaces?.contains(where: { $0.id == m.workspaceID }) == true {
            if let i = state.projects?.firstIndex(where: { $0.id == m.projectID }) { state.projects?[i].workspaceID = m.workspaceID }
        }
        return state
    }

    func project(_ id: UUID?) -> Project? {
        guard let id else { return nil }
        return projects?.first { $0.id == id }
    }

    /// The app's presets; a state file without them gets the app's defaults.
    var presetList: [(id: String, label: String, command: String)] {
        if let presets, !presets.isEmpty {
            return presets.map { ($0.id.uuidString, $0.label ?? "", $0.command ?? "") }
        }
        return [("default-shell", "Shell", ""), ("default-claude", "Claude", "claude"), ("default-codex", "Codex", "codex")]
    }
}
