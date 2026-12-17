import AppKit
import SwiftTerm
import TerminalyKit

/// Terminal view for one hosted session. The process lives in the `tly` daemon;
/// this view only renders output and forwards input/resizes.
final class AgentTerminalView: TerminalView {
    let sessionID: UUID
    fileprivate lazy var bridge = TerminalBridge(view: self)

    init(sessionID: UUID) {
        self.sessionID = sessionID
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        terminalDelegate = bridge
        font = TerminalFont.make(family: TerminalPrefs.fontFamily, size: TerminalPrefs.fontSize)
        TerminalTheme.current.apply(to: self)
        optionAsMetaKey = TerminalPrefs.optionAsMeta
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyRenderer()
    }

    /// SwiftTerm's Metal renderer draws on its own thread from a glyph atlas; the default CoreGraphics
    /// one rebuilds attributed strings on the main thread for every repaint (most of the app's CPU
    /// while an agent animates its status line). Metal needs a window, and stops its loop without one.
    func applyRenderer() {
        guard window != nil else { return }
        let wanted = TerminalPrefs.gpuRendering
        guard wanted != isUsingMetalRenderer else { return }
        do {
            try setUseMetal(wanted)
        } catch {
            NSLog("Terminaly: GPU rendering unavailable: \(error)")
        }
    }

    /// Last grid size reported by SwiftTerm through `sizeChanged`.
    var gridSize: (cols: Int, rows: Int) = (80, 24)

    /// Visible screen + scrollback as plain text.
    func screenText() -> String {
        selectAll()
        defer { selectNone() }
        return getSelection() ?? ""
    }
}

/// Separate delegate object to avoid clashing with TerminalView's own public methods.
@MainActor
final class TerminalBridge: TerminalViewDelegate {
    weak var view: AgentTerminalView?
    weak var registry: TerminalRegistry?

    init(view: AgentTerminalView) { self.view = view }

    nonisolated func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        MainActor.assumeIsolated {
            guard let view else { return }
            view.gridSize = (newCols, newRows)
            registry?.resize(view.sessionID, cols: newCols, rows: newRows)
        }
    }

    nonisolated func setTerminalTitle(source: TerminalView, title: String) {
        MainActor.assumeIsolated {
            guard let view else { return }
            registry?.store?.terminalTitleChanged(view.sessionID, title: title)
        }
    }

    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func send(source: TerminalView, data: ArraySlice<UInt8>) {
        MainActor.assumeIsolated {
            guard let view else { return }
            registry?.client.sendInput(view.sessionID, data)
        }
    }

    nonisolated func scrolled(source: TerminalView, position: Double) {}

    nonisolated func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        if let url = URL(string: link) {
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
        }
    }

    nonisolated func bell(source: TerminalView) {
        DispatchQueue.main.async { NSSound.beep() }
    }

    nonisolated func clipboardCopy(source: TerminalView, content: Data) {
        guard let s = String(data: content, encoding: .utf8) else { return }
        DispatchQueue.main.async {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(s, forType: .string)
        }
    }

    nonisolated func clipboardRead(source: TerminalView) -> Data? { nil }

    nonisolated func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}

    nonisolated func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}

enum TerminalPrefs {
    static var fontSize: CGFloat {
        let v = UserDefaults.standard.double(forKey: "terminalFontSize")
        return v > 0 ? v : 13
    }
    static var optionAsMeta: Bool {
        UserDefaults.standard.object(forKey: "optionAsMeta") as? Bool ?? true
    }
    /// Off in snapshot mode: `cacheDisplay` cannot capture a Metal layer.
    static var gpuRendering: Bool {
        if let forced = ProcessInfo.processInfo.environment["TERMINALY_GPU"] { return forced == "1" }
        if ProcessInfo.processInfo.environment["TERMINALY_SNAPSHOT_DIR"] != nil { return false }
        return UserDefaults.standard.object(forKey: "terminalGPU") as? Bool ?? true
    }
    static var fontFamily: String {
        UserDefaults.standard.string(forKey: "terminalFontFamily") ?? ""
    }
}

/// Maps sessions to terminal views and talks to the session host.
@MainActor
final class TerminalRegistry {
    weak var store: AppStore?
    let client = DaemonClient()
    fileprivate var views: [UUID: AgentTerminalView] = [:]
    fileprivate var running: Set<UUID> = []
    /// Sessions this app asked the host to create; their `sessions` event arrives before the reply.
    private var starting: Set<UUID> = []
    private var afterDisconnect: (() -> Void)?
    /// A host that takes longer than this to answer is taken as hung: it accepts connections
    /// (the kernel does) but its queue never runs, so sessions would sit in Starting forever.
    static var replyTimeout: TimeInterval = 8

    init() {
        client.onOutput = { [weak self] id, bytes in
            guard let self, let view = self.views[id] else { return }
            view.feed(byteArray: bytes)
            self.store?.outputReceived(id)
        }
        client.onEvent = { [weak self] msg in self?.handle(msg) }
        client.onDisconnect = { [weak self] in
            guard let self else { return }
            for id in self.running { self.store?.applyStatus(id, status: "exited", detail: nil, notify: false, exitCode: nil) }
            self.running.removeAll()
            self.afterDisconnect?()
        }
    }

    func view(for id: UUID) -> AgentTerminalView? { views[id] }

    func isRunning(_ id: UUID) -> Bool { running.contains(id) }

    /// Connects to the host and re-attaches sessions that survived an app restart.
    func connect(completion: @escaping ([SessionInfo]) -> Void) {
        do {
            try client.connect()
        } catch {
            NSLog("Terminaly: session host unavailable: \(error)")
            completion([])
            return
        }
        client.request(Message(type: "list"), timeout: Self.replyTimeout) { [weak self] reply in
            guard let self else { return }
            if reply.error == DaemonClient.timeoutError { self.store?.hostNotResponding() }
            let list = reply.sessions ?? []
            for info in list where info.running {
                self.running.insert(info.id)
                self.attach(info.id)
            }
            completion(list)
        }
    }

    private func makeView(_ id: UUID) -> AgentTerminalView {
        if let v = views[id] { return v }
        let v = AgentTerminalView(sessionID: id)
        v.bridge.registry = self
        views[id] = v
        return v
    }

    func start(_ session: Session, cwd: String, command: String? = nil) {
        let view = makeView(session.id)
        var m = Message(type: "create", id: session.id)
        m.command = command ?? session.command
        m.cwd = cwd
        // The host keeps it and lists it: how `tly sbx-bridge` and the web learn which sandbox the session shows.
        m.sandbox = session.sandbox
        (m.cols, m.rows) = view.gridSize
        starting.insert(session.id)
        // The host holds the start of a sandbox session while sbx is still stopping that sandbox.
        client.request(m, timeout: session.sandbox == nil ? Self.replyTimeout : max(Self.replyTimeout, 60)) { [weak self] reply in
            guard let self else { return }
            self.starting.remove(session.id)
            if let error = reply.error {
                let hung = error == DaemonClient.timeoutError
                view.feed(text: hung ? "\r\n[Terminaly] the session host is not responding\r\n"
                                     : "\r\n[Terminaly] could not start session: \(error)\r\n")
                self.store?.applyStatus(session.id, status: "exited", detail: nil, notify: false, exitCode: nil)
                if hung { self.store?.hostNotResponding() }
                return
            }
            self.running.insert(session.id)
            self.attach(session.id)
        }
    }

    /// A session that could not be started before reaching the host, shown like a refused `create`.
    func failStart(_ id: UUID, message: String) {
        makeView(id).feed(text: "\r\n[Terminaly] could not start session: \(message)\r\n")
        store?.applyStatus(id, status: "exited", detail: nil, notify: false, exitCode: nil)
    }

    private func attach(_ id: UUID) {
        let view = makeView(id)
        client.request(Message(type: "attach", id: id)) { [weak self] reply in
            guard let self, reply.error == nil else { return }
            if let info = reply.sessions?.first {
                self.store?.applyStatus(id, status: info.status, detail: info.status == "working" ? info.detail : nil,
                                        notify: false, exitCode: info.exitCode,
                                        permission: info.permission ?? false, agentSessionID: info.agentSessionID)
            }
            // Nudge the size so full-screen programs repaint after the replay.
            let (cols, rows) = view.gridSize
            self.resize(id, cols: max(cols - 1, 2), rows: rows)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                let (c, r) = view.gridSize
                self?.resize(id, cols: c, rows: r)
            }
        }
    }

    func resize(_ id: UUID, cols: Int, rows: Int) {
        guard running.contains(id) else { return }
        var m = Message(type: "resize", id: id)
        m.cols = cols
        m.rows = rows
        client.request(m)
    }

    /// Kills the process and forgets it in the host.
    func stop(_ id: UUID) {
        client.request(Message(type: "remove", id: id))
        running.remove(id)
        views.removeValue(forKey: id)?.removeFromSuperview()
    }

    /// SIGSTOP / SIGCONT of the session's processes in the host.
    func setPaused(_ id: UUID, _ paused: Bool) {
        guard running.contains(id) else { return }
        client.request(Message(type: paused ? "pause" : "continue", id: id))
    }

    /// Types text into the session, then Enter 100 ms later in the host (`tly send --enter`):
    /// agent TUIs take both arriving together as a paste, where Enter is a newline.
    func sendLine(_ id: UUID, _ text: String) {
        guard running.contains(id) else { return }
        var m = Message(type: "send", id: id)
        m.text = text
        m.enter = true
        client.request(m)
    }

    func stopAll() {
        for id in Array(running) { stop(id) }
    }

    private func handle(_ msg: Message) {
        if msg.type == "sessions" {
            // Started by someone else (the web, `tly new`, a resume from the browser): show it here too.
            for info in msg.sessions ?? [] where info.running && !running.contains(info.id) && !starting.contains(info.id) {
                store?.adopt(info)
                views.removeValue(forKey: info.id)?.removeFromSuperview()  // old output of a restarted session
                running.insert(info.id)
                attach(info.id)
            }
            return
        }
        if msg.type == "crons" {
            store?.crons = msg.crons ?? []
            return
        }
        if msg.type == "ideas" {
            store?.applyIdeas(msg.ideas ?? [])
            return
        }
        guard let id = msg.id else { return }
        switch msg.type {
        case "status":
            if msg.status == "exited" { running.remove(id) }
            store?.applyStatus(id, status: msg.status ?? "idle", detail: msg.detail,
                               notify: msg.notify ?? false, exitCode: msg.exitCode,
                               permission: msg.permission ?? false, agentSessionID: msg.agentSessionID)
        case "removed":
            running.remove(id)
        default:
            break
        }
    }

    func focus(_ id: UUID) {
        guard let view = views[id] else { return }
        DispatchQueue.main.async {
            view.window?.makeFirstResponder(view)
        }
    }

    /// A browser attached through `tly web` may have resized the PTY; back on the Mac, the visible
    /// terminals take their size back.
    func reassertSizes() {
        for (id, v) in views where v.window != nil {
            resize(id, cols: v.gridSize.cols, rows: v.gridSize.rows)
        }
    }

    func applyPrefs() {
        let theme = TerminalTheme.current
        let font = TerminalFont.make(family: TerminalPrefs.fontFamily, size: TerminalPrefs.fontSize)
        for v in views.values {
            v.font = font
            theme.apply(to: v)
            v.optionAsMetaKey = TerminalPrefs.optionAsMeta
            v.applyRenderer()
        }
    }
}

extension TerminalRegistry {
    /// Shuts the host down, sessions included, and connects to a new one, started from this app's `tly`.
    func restartHost(completion: @escaping ([SessionInfo]) -> Void) {
        guard client.isConnected else { return connect(completion: completion) }
        var done = false
        let oldPID = client.hostPID
        let reconnect = { [weak self] (hung: Bool) in
            guard let self, !done else { return }
            done = true
            self.afterDisconnect = nil
            // The timeout path: the old host never closed the connection.
            self.client.disconnect()
            // A hung host never runs `shutdown` and keeps the socket: new connections would reach it again.
            if hung, let oldPID { Self.killIfAlive(oldPID) }
            for id in self.running { self.store?.applyStatus(id, status: "exited", detail: nil, notify: false, exitCode: nil) }
            self.running.removeAll()
            self.connect(completion: completion)
        }
        // The old host removes its socket at once and closes the connection as it exits: only then is
        // there nothing to connect to, and a new host gets started.
        afterDisconnect = { reconnect(false) }
        client.request(Message(type: "shutdown"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { reconnect(true) }
    }

    /// SIGKILL, then waits (up to 1 s) for it to be gone, reaping it if the app started it.
    private static func killIfAlive(_ pid: pid_t) {
        var status: Int32 = 0
        if waitpid(pid, &status, WNOHANG) == pid || kill(pid, 0) != 0 { return }
        NSLog("Terminaly: session host \(pid) did not shut down, killing it")
        kill(pid, SIGKILL)
        for _ in 0..<20 {
            if waitpid(pid, &status, WNOHANG) == pid || kill(pid, 0) != 0 { return }
            usleep(50_000)
        }
    }

    /// Self-test helper: drops the connection and all views as if the app had quit, then reconnects.
    func simulateRelaunch(completion: @escaping ([SessionInfo]) -> Void) {
        client.disconnect()
        for v in views.values { v.removeFromSuperview() }
        views.removeAll()
        running.removeAll()
        connect(completion: completion)
    }
}
