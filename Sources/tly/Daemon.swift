import Darwin
import Foundation
import TerminalyKit

/// Hosts every session in one process. Everything runs on `queue`; idle cost is zero
/// (kqueue-backed dispatch sources, no polling except a 30 s idle-exit check).
final class Daemon {
    let queue = DispatchQueue(label: "tly.daemon")
    private var sessions: [UUID: HostedSession] = [:]
    /// Removed sessions whose processes have not exited yet. They must stay alive until then: with the
    /// session gone nobody reads or closes its PTY, and its processes hang forever while exiting.
    private var dying: [UUID: HostedSession] = [:]
    /// Sandboxes being stopped, each with the `create`s that wait for it.
    private var stoppingSandboxes: [String: [() -> Void]] = [:]
    private var clients: [ObjectIdentifier: Client] = [:]
    private var listenSource: DispatchSourceRead?
    private let hooks = HookServer()
    private lazy var crons = CronScheduler(queue: queue)
    private let ideas = IdeaStore()
    private var idleSince = Date()
    private var idleTimer: DispatchSourceTimer?
    static let idleExitSeconds: TimeInterval = 60

    func run() -> Never {
        signal(SIGPIPE, SIG_IGN)
        signal(SIGHUP, SIG_IGN)

        let path = TerminalyPaths.socket
        if let fd = try? UnixSocket.connect(path) {
            close(fd)
            log("already running at \(path)")
            exit(0)
        }
        let lfd: Int32
        do {
            lfd = try UnixSocket.listen(path)
        } catch {
            log("listen failed: \(error)")
            exit(1)
        }
        UnixSocket.setNonBlocking(lfd)

        hooks.onEvent = { [weak self] id, event, payload in
            nonisolated(unsafe) let p = payload
            self?.queue.async { self?.sessions[id]?.hookEvent(event, payload: p) }
        }
        hooks.start()

        crons.start = { [weak self] job in self?.startCron(job) }
        crons.onChange = { [weak self] in
            guard let self else { return }
            var event = Message(type: "crons")
            event.crons = self.crons.jobs
            self.broadcast(event)
        }
        ideas.onChange = { [weak self] in
            guard let self else { return }
            var event = Message(type: "ideas")
            event.ideas = self.ideas.ideas
            self.broadcast(event)
        }
        queue.async { [weak self] in
            self?.crons.load()
            self?.ideas.load()
        }

        let ls = DispatchSource.makeReadSource(fileDescriptor: lfd, queue: queue)
        ls.setEventHandler { [weak self] in self?.accept(lfd) }
        listenSource = ls
        ls.resume()

        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 30, repeating: 30)
        t.setEventHandler { [weak self] in self?.checkIdle() }
        idleTimer = t
        t.resume()

        // Clean shutdown on SIGTERM/SIGINT: hang up all sessions.
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: queue)
            src.setEventHandler { [weak self] in self?.shutdown() }
            src.resume()
            signalSources.append(src)
        }

        log("listening on \(path), hook port \(hooks.port.map(String.init) ?? "none"), pid \(getpid())")
        dispatchMain()
    }

    private var signalSources: [DispatchSourceSignal] = []

    private func shutdown() {
        log("shutting down")
        for s in sessions.values { s.terminate() }
        unlink(TerminalyPaths.socket)
        queue.asyncAfter(deadline: .now() + 0.5) { exit(0) }
    }

    private func checkIdle() {
        // A scheduled task waiting for its time keeps the host up: nobody else would run it.
        let busy = !clients.isEmpty || !dying.isEmpty || !stoppingSandboxes.isEmpty || crons.hasEnabled || ideasInWork > 0
            || sessions.values.contains { $0.running }
        if busy {
            idleSince = Date()
        } else if Date().timeIntervalSince(idleSince) > Self.idleExitSeconds {
            log("idle, exiting")
            unlink(TerminalyPaths.socket)
            exit(0)
        }
    }

    // MARK: Clients

    private func accept(_ lfd: Int32) {
        while true {
            let fd = Darwin.accept(lfd, nil, nil)
            if fd < 0 { return }
            guard UnixSocket.peerIsSameUser(fd) else {
                close(fd)
                continue
            }
            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            UnixSocket.setNonBlocking(fd)
            let client = Client(fd: fd, queue: queue)
            client.onFrame = { [weak self, weak client] frame in
                guard let self, let client else { return }
                self.handle(frame, from: client)
            }
            client.onClose = { [weak self, weak client] in
                guard let self, let client else { return }
                self.clients[ObjectIdentifier(client)] = nil
            }
            clients[ObjectIdentifier(client)] = client
            client.start()
        }
    }

    private func broadcast(_ message: Message) {
        let bytes = Frame.json(message)
        for c in clients.values { c.send(bytes) }
    }

    private func handle(_ frame: Frame, from client: Client) {
        if let (id, bytes) = frame.sessionData, frame.kind == .input {
            sessions[id]?.write(bytes)
            return
        }
        guard let msg = frame.message else { return }
        var reply = Message(type: msg.type, reqID: msg.reqID, id: msg.id)

        switch msg.type {
        case "hello":
            reply.version = TerminalyPaths.protocolVersion

        case "list":
            reply.sessions = sessions.values.map(\.info).sorted { $0.createdAt < $1.createdAt }

        case "create":
            // Its sandbox is still being stopped after the last session left it (a restart is stop and start
            // in a row): starting now would let that stop land on the new agent. Answered when it is done.
            if let box = msg.sandbox, stoppingSandboxes[box] != nil {
                stoppingSandboxes[box]?.append { [weak self] in self?.handle(frame, from: client) }
                return
            }
            let id = msg.id ?? UUID()
            if let existing = sessions[id], existing.running {
                reply.error = "session already running"
                break
            }
            // A parent this host doesn't know (older run, removed session) is no parent.
            let parent = msg.parent.flatMap { sessions[$0] }
            if let parent {
                if parent.parent != nil {
                    reply.error = "a worker session cannot start workers"
                    break
                }
                // A runaway agent must not fill the machine with agents. Read here (a small local file,
                // only when a worker starts) so the setting applies without restarting the host.
                let limit = DaemonConfig.effectiveMaxWorkers
                if sessions.values.filter({ $0.running && $0.parent == parent.id }).count >= limit {
                    reply.error = "worker limit reached (\(limit) running): wait for one to finish or kill it"
                    break
                }
            }
            if msg.prompt != nil && (msg.command ?? "").isEmpty {
                reply.error = "a prompt needs a command"
                break
            }
            let s = HostedSession(id: id, command: msg.command ?? "", cwd: msg.cwd ?? NSHomeDirectory(), queue: queue,
                                  parent: parent?.id, title: msg.title, prompt: msg.prompt,
                                  projectPath: msg.projectPath, branch: msg.branch, sandbox: msg.sandbox)
            wire(s)
            guard s.start(cols: msg.cols ?? 80, rows: msg.rows ?? 24, hookPort: hooks.port, hookToken: hooks.token) else {
                reply.error = "spawn failed"
                break
            }
            sessions[id] = s
            reply.id = id
            reply.sessions = [s.info]
            var event = Message(type: "sessions")
            event.sessions = [s.info]
            broadcast(event)

        case "attach":
            guard let id = msg.id, let s = sessions[id] else { reply.error = "no such session"; break }
            client.attached.insert(id)
            // Reply first so the client creates its view, then the replay, then live output.
            reply.sessions = [s.info]
            client.send(Frame.json(reply))
            client.sendReplay(Frame.data(.output, session: id, bytes: s.replay), session: id)
            return

        case "detach":
            if let id = msg.id { client.attached.remove(id) }

        case "resize":
            if let id = msg.id, let s = sessions[id] {
                let (cols, rows) = (msg.cols ?? 80, msg.rows ?? 24)
                s.resize(cols: cols, rows: rows)
                // One size per session, shared by every screen showing it: the others must follow
                // or they draw output laid out for another size.
                var e = Message(type: "resized", id: id)
                e.cols = cols
                e.rows = rows
                let frame = Frame.json(e)
                for c in clients.values where c !== client && c.attached.contains(id) { c.send(frame) }
            }

        case "send":
            guard let id = msg.id, let s = sessions[id] else { reply.error = "no such session"; break }
            let text = msg.text ?? ""
            s.write(Array(text.utf8))
            if msg.enter == true {
                // Agent TUIs take text and Enter arriving together as a paste, where Enter is a newline.
                let delay: Double = text.isEmpty ? 0 : 0.1
                queue.asyncAfter(deadline: .now() + delay) { [weak s] in s?.write([13]) }
            }
            reply.turns = s.turns
            reply.status = s.status

        case "hook":
            // An agent event that came another way than the hook server: from a sandbox, where the agent
            // cannot reach it (`tly sbx-bridge`). Same local socket, same user. Never from the web.
            guard let id = msg.id, let s = sessions[id] else { reply.error = "no such session"; break }
            let allowed: Set<String> = ["UserPromptSubmit", "Stop", "Notification", "PermissionRequest", "SessionStart"]
            guard let event = msg.detail, allowed.contains(event) else { reply.error = "unknown event"; break }
            let payload = msg.text.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
            s.hookEvent(event, payload: payload ?? [:])
            reply.status = s.status

        case "kill":
            guard let id = msg.id, let s = sessions[id] else { reply.error = "no such session"; break }
            s.terminate()

        case "remove":
            guard let id = msg.id, drop(id) else { reply.error = "no such session"; break }

        case "pause", "continue":
            guard let id = msg.id, let s = sessions[id], s.running else { reply.error = "no such session"; break }
            if msg.type == "pause" { s.pause() } else { s.resume() }

        case "stats":
            let parents = ProcessStats.parentMap()
            reply.usage = sessions.values.filter(\.running).map {
                SessionUsage(id: $0.id, usage: ProcessStats.treeUsage(of: $0.pid, parents: parents))
            }
            reply.hostUsage = ProcessStats.usage(of: getpid())

        case "logs":
            guard let id = msg.id, let s = sessions[id] else { reply.error = "no such session"; break }
            let text = String(decoding: s.replay, as: UTF8.self)
            let lines = text.components(separatedBy: "\n").suffix(msg.lines ?? 200)
            reply.text = lines.joined(separator: "\n")

        case "result":
            guard let id = msg.id, let s = sessions[id] else { reply.error = "no such session"; break }
            reply.text = s.result
            reply.turns = s.turns
            reply.status = s.status

        case "cronList":
            reply.crons = crons.jobs

        case "cronAdd":
            guard let job = msg.cron else { reply.error = "missing scheduled task"; break }
            switch crons.add(job) {
            case .success(let kept): reply.cron = kept
            case .failure(let failure): reply.error = failure.message
            }

        case "cronSet":
            guard let id = msg.id, let enabled = msg.enabled else { reply.error = "missing id or state"; break }
            reply.error = crons.setEnabled(id, enabled)

        case "cronRemove":
            guard let id = msg.id, crons.remove(id) else { reply.error = "no such scheduled task"; break }

        case "cronRun":
            guard let id = msg.id, crons.runNow(id) else { reply.error = "no such scheduled task"; break }

        case "ideaList":
            reply.ideas = ideas.ideas

        case "ideaAdd":
            guard let idea = msg.idea else { reply.error = "missing idea"; break }
            switch ideas.add(idea) {
            case .success(let kept): reply.idea = kept
            case .failure(let failure): reply.error = failure.message
            }

        case "ideaSet":
            guard let idea = msg.idea else { reply.error = "missing idea"; break }
            reply.error = ideas.edit(idea)

        case "ideaRemove":
            guard let id = msg.id, ideas.remove(id) else { reply.error = "no such idea"; break }

        case "ideaPolish":
            guard let id = msg.id else { reply.error = "missing id"; break }
            reply.error = polishIdea(id)

        case "ideaSay":
            guard let id = msg.id else { reply.error = "missing id"; break }
            reply.error = sayToIdea(id, msg.text ?? "", cols: msg.cols ?? 120, rows: msg.rows ?? 32)

        case "ideaMerge", "ideaDiscard":
            guard let id = msg.id else { reply.error = "missing id"; break }
            reply.error = closeIdea(id, merge: msg.type == "ideaMerge")

        case "ideaLaunch":
            guard let id = msg.id else { reply.error = "missing id"; break }
            reply.error = launchIdea(id, cols: msg.cols ?? 120, rows: msg.rows ?? 32)

        case "shutdown":
            client.send(Frame.json(reply))
            shutdown()
            return

        default:
            reply.error = "unknown request \(msg.type)"
        }
        client.send(Frame.json(reply))
    }

    /// Forgets a session, ending it first if it runs. false if there is none.
    @discardableResult
    private func drop(_ id: UUID) -> Bool {
        guard let s = sessions.removeValue(forKey: id) else { return false }
        s.onOutput = nil
        s.onStatus = nil
        s.onExit = nil
        if s.running {
            dying[id] = s
            s.onExit = { [weak self] s in
                self?.dying[s.id] = nil
                self?.stopSandbox(of: s)
            }
        }
        s.terminate()
        broadcast(Message(type: "removed", id: id))
        return true
    }

    private func wire(_ s: HostedSession) {
        s.onOutput = { [weak self] session, bytes in
            guard let self else { return }
            let frame = Frame.data(.output, session: session.id, bytes: bytes)
            for c in self.clients.values where c.attached.contains(session.id) { c.send(frame) }
        }
        s.onStatus = { [weak self] session, detail, notify in
            var m = Message(type: "status", id: session.id)
            m.status = session.status
            m.detail = detail
            m.notify = notify
            m.exitCode = session.exitCode
            m.permission = session.permissionPending
            m.agentSessionID = session.agentSessionID
            m.turns = session.turns
            self?.broadcast(m)
            self?.followIdea(session)
        }
        s.onExit = { [weak self] session in
            self?.log("session \(session.id) exited code=\(session.exitCode.map(String.init) ?? "signal")")
            // A scheduled run whose command failed by itself: the task says so.
            if session.closeWhenDone, !session.closedByHost, let code = session.exitCode, code != 0 {
                self?.crons.failed(session.id, error: "the run ended with status \(code)")
                self?.ideas.update(session.id) { $0.error = "the agent ended with status \(code)" }
            }
            self?.refreshChanges(session.id)
            self?.stopSandbox(of: session)
        }
    }

    /// A scheduled task's run: a session with the task's id, so every run shows as the same session, started
    /// again with a clean conversation. One that is still busy is left alone and the run is skipped.
    private func startCron(_ job: CronJob, attempt: Int = 0) {
        if let old = sessions[job.id], old.running {
            if old.permissionPending {
                crons.finished(job.id, error: "skipped: the previous run waits for a permission")
                return
            }
            if ["working", "starting", "paused"].contains(old.status) {
                crons.finished(job.id, error: "skipped: the previous run is still \(old.status)")
                return
            }
            guard attempt < 10 else {
                crons.finished(job.id, error: "skipped: the previous run did not stop")
                return
            }
            // Done with its turn and sitting at the prompt: it makes way for the new run.
            if attempt == 0 { old.terminate() }
            queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.startCron(job, attempt: attempt + 1) }
            return
        }
        guard FileManager.default.fileExists(atPath: job.folder) else {
            crons.finished(job.id, error: "the folder is gone: \(job.folder)")
            return
        }
        let s = HostedSession(id: job.id, command: job.command, cwd: job.folder, queue: queue,
                              title: job.title, prompt: job.prompt, projectPath: job.folder)
        s.closeWhenDone = job.keepOpen != true
        wire(s)
        guard s.start(cols: 120, rows: 32, hookPort: hooks.port, hookToken: hooks.token) else {
            crons.finished(job.id, error: "spawn failed")
            return
        }
        sessions[job.id] = s
        log("scheduled task \(job.id) \"\(job.title)\" started")
        var event = Message(type: "sessions")
        event.sessions = [s.info]
        broadcast(event)
        crons.finished(job.id, error: nil)
    }

    // MARK: Ideas

    /// Ideas a model or git is busy with: the host stays up until they come back.
    private var ideasInWork = 0

    /// Asks the model for the idea's brief. nil, or why it did not start. With `message`, what its author
    /// said after the first brief or the model's questions: the model goes on from there.
    private func polishIdea(_ id: UUID, message: String? = nil) -> String? {
        guard let idea = ideas.idea(id) else { return "no such idea" }
        guard idea.state == .new || idea.state == .ready else { return "the idea is \(idea.state.rawValue)" }
        let prompt = message.map { idea.refinePrompt($0) } ?? idea.polishPrompt
        let resume = message == nil ? nil : idea.polishSession
        ideas.update(id) { kept in
            kept.state = .polishing
            kept.error = nil
            if let message {
                kept.note(.me, message)
                // Answered, and kept in the thread.
                kept.questions = nil
            }
        }
        ideasInWork += 1
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var session = resume
            var result = IdeaStore.runPolish(idea, prompt: prompt, resume: resume)
            // No conversation to go on with (the first time, or it is gone): a new one, with a name to
            // find it by. The prompt stands on its own.
            if resume == nil || { if case .failure = result { return true } else { return false } }() {
                let fresh = UUID().uuidString.lowercased()
                result = IdeaStore.runPolish(idea, prompt: prompt, session: fresh)
                session = fresh
            }
            self?.queue.async {
                guard let self else { return }
                self.ideasInWork -= 1
                // Deleted or edited meanwhile: the answer is about an idea that is no more.
                guard self.ideas.idea(id)?.state == .polishing else { return }
                self.ideas.update(id) { kept in
                    kept.state = kept.brief == nil ? .new : .ready
                    switch result {
                    case .failure(let failure): kept.error = failure.message
                    case .success(let output):
                        kept.polishSession = session
                        let (brief, questions) = Idea.parsePolish(output)
                        if let brief { kept.brief = brief; kept.questions = nil; kept.state = .ready }
                        else if let questions { kept.questions = questions; kept.note(.model, questions) }
                        else { kept.error = "the model answered nothing" }
                    }
                }
                self.log("idea \(id) polished: \(self.ideas.idea(id)?.state.rawValue ?? "gone")")
            }
        }
        return nil
    }

    /// Starts the agent on the idea, in its worktree: a session with the idea's id, which stops when its
    /// turn is done so nothing stays open with nobody in front of it. nil, or why it did not start.
    private func launchIdea(_ id: UUID, cols: Int, rows: Int) -> String? {
        guard let idea = ideas.idea(id) else { return "no such idea" }
        guard [.new, .ready, .launched].contains(idea.state) else { return "the idea is \(idea.state.rawValue)" }
        if let old = sessions[id], old.running { return "its session is still running" }
        let before = idea.state
        ideas.update(id) { $0.state = .launching; $0.error = nil }
        ideasInWork += 1
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let place = IdeaStore.prepareWorktree(for: idea)
            self?.queue.async {
                guard let self else { return }
                self.ideasInWork -= 1
                guard var kept = self.ideas.idea(id), kept.state == .launching else { return }
                func failed(_ why: String) { self.ideas.update(id) { $0.state = before; $0.error = why } }
                guard case .success(let (cwd, repo, branch)) = place else {
                    if case .failure(let failure) = place { failed(failure.message) }
                    return
                }
                if let old = self.sessions[id], old.running { return failed("its session is still running") }
                kept.branch = branch
                guard self.startAgent(of: kept, command: IdeaStore.agentCommand, prompt: kept.launchPrompt, cwd: cwd,
                                      project: repo, cols: cols, rows: rows) else { return failed("spawn failed") }
                self.log("idea \(id) \"\(kept.title)\" launched in \(cwd)")
                // A new conversation: the one of an earlier launch is not this one's.
                self.ideas.update(id) { $0.state = .launched; $0.branch = branch; $0.worktree = cwd; $0.agentSession = nil }
            }
        }
        return nil
    }

    /// The idea's session: its id, so every run of its agent is the same session.
    private func startAgent(of idea: Idea, command: String, prompt: String, cwd: String, project: String,
                            cols: Int, rows: Int) -> Bool {
        let s = HostedSession(id: idea.id, command: command, cwd: cwd, queue: queue, title: idea.title, prompt: prompt,
                              projectPath: project, branch: idea.branch)
        s.closeWhenDone = true
        s.quietMeansWaiting = true
        wire(s)
        guard s.start(cols: max(2, min(cols, 1000)), rows: max(1, min(rows, 1000)),
                      hookPort: hooks.port, hookToken: hooks.token) else { return false }
        sessions[idea.id] = s
        ideaTurns[idea.id] = 0
        var event = Message(type: "sessions")
        event.sessions = [s.info]
        broadcast(event)
        return true
    }

    /// What its author says next about an idea. Before it is launched it goes to the model, which writes
    /// the brief again; afterwards to its agent, whose stopped conversation is gone on with. nil, or why not.
    private func sayToIdea(_ id: UUID, _ said: String, cols: Int, rows: Int) -> String? {
        guard let idea = ideas.idea(id) else { return "no such idea" }
        let text = said.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "nothing to say" }
        if text.count > Idea.maxLength { return "that is too long" }
        switch idea.state {
        case .new, .ready:
            return polishIdea(id, message: text)
        case .launched:
            if let s = sessions[id], s.running {
                // Enter would answer the dialog instead.
                if s.permissionPending { return "its agent waits for a permission: answer that first" }
                if s.status == "paused" { return "its session is paused" }
                s.write(Array(text.utf8))
                // Text and Enter arriving together are taken for a paste.
                queue.asyncAfter(deadline: .now() + 0.1) { [weak s] in s?.write([13]) }
            } else {
                let cwd = idea.worktree ?? idea.folder
                guard FileManager.default.fileExists(atPath: cwd) else { return "its worktree is gone: \(cwd)" }
                // Its own conversation if the agent told its name; else a new one, told what this is about.
                let resume = AgentResume.command(for: IdeaStore.agentCommand, agentSessionID: idea.agentSession)
                guard startAgent(of: idea, command: resume ?? IdeaStore.agentCommand,
                                 prompt: resume == nil ? idea.followPrompt(text) : text, cwd: cwd, project: idea.folder,
                                 cols: cols, rows: rows) else { return "spawn failed" }
                log("idea \(id) goes on: \(resume == nil ? "new conversation" : "resumed")")
            }
            ideas.update(id) { $0.note(.me, text); $0.error = nil }
            return nil
        default:
            return "the idea is \(idea.state.rawValue)"
        }
    }

    /// Turns each idea's agent has finished, as far as the thread has them.
    private var ideaTurns: [UUID: Int] = [:]

    /// A status of an idea's session: the name of its conversation, to go on with it once stopped, and the
    /// report of each turn it ends, into the thread.
    private func followIdea(_ session: HostedSession) {
        guard let idea = ideas.idea(session.id), idea.state == .launched else { return }
        if let sid = session.agentSessionID, sid != idea.agentSession { ideas.update(idea.id) { $0.agentSession = sid } }
        guard session.turns > ideaTurns[idea.id] ?? 0 else { return }
        ideaTurns[idea.id] = session.turns
        // Only what the agent itself said: without hooks the "turn" is whatever was on its terminal.
        if session.hookDriven, let report = session.result { ideas.update(idea.id) { $0.note(.agent, report) } }
        refreshChanges(idea.id)
    }

    /// What the idea's branch holds, counted again: after a turn and when its session ends.
    private func refreshChanges(_ id: UUID) {
        guard let idea = ideas.idea(id), idea.state == .launched, idea.branch != nil else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let changes = IdeaStore.changes(of: idea)
            self?.queue.async {
                guard let self, let kept = self.ideas.idea(id), kept.state == .launched, kept.changes != changes else { return }
                self.ideas.update(id) { $0.changes = changes }
            }
        }
    }

    /// Ends a launched idea: its branch merged into the project's, or its work thrown away. Either way its
    /// worktree goes, and its session with it. nil, or why it did not start; the outcome comes with `ideas`.
    private func closeIdea(_ id: UUID, merge: Bool) -> String? {
        guard let idea = ideas.idea(id) else { return "no such idea" }
        guard idea.state == .launched else { return "the idea is \(idea.state.rawValue)" }
        let wasRunning = sessions[id]?.running == true
        if merge {
            if idea.branch == nil { return "the idea has no branch: its agent worked in the project's folder" }
            if wasRunning { return "its agent is still at it: wait for it or stop its session first" }
        }
        ideas.update(id) { $0.state = .merging; $0.error = nil }
        // Thrown away: its agent has nothing left to do.
        if !merge { drop(id) }
        ideasInWork += 1
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // The agent's processes get two seconds to go before their folder does.
            if wasRunning { Thread.sleep(forTimeInterval: 2.5) }
            var target: String?
            var failure: String?
            if merge {
                switch IdeaStore.merge(idea) {
                case .success(let branch): target = branch
                case .failure(let error): failure = error.message
                }
            } else {
                failure = IdeaStore.discard(idea)?.message
            }
            self?.queue.async {
                guard let self else { return }
                self.ideasInWork -= 1
                guard self.ideas.idea(id)?.state == .merging else { return }
                if let failure {
                    self.ideas.update(id) { $0.state = .launched; $0.error = failure }
                    return
                }
                self.drop(id)
                self.forget(id)
                self.ideaTurns[id] = nil
                self.ideas.update(id) { kept in
                    kept.branch = nil
                    kept.worktree = nil
                    kept.agentSession = nil
                    if merge {
                        kept.state = .done
                        kept.merged = target
                    } else {
                        kept.state = kept.brief == nil ? .new : .ready
                        kept.changes = nil
                    }
                }
                self.log("idea \(id) \(merge ? "merged into \(target ?? "?")" : "discarded")")
            }
        }
        return nil
    }

    /// The saved session of an idea whose worktree is gone: the app keeps the list, so it is asked the way
    /// the web page asks, and the page sees it gone at once.
    private func forget(_ id: UUID) {
        _ = WebChanges.update { $0.deleted = ($0.deleted ?? []) + [id] }
    }

    /// Ending a sandbox session only cuts `sbx run`: the agent inside keeps running, and going back in
    /// would start a second one next to it. Stopping the sandbox ends it; reopening starts it again.
    /// Not while another session still shows the same sandbox.
    private func stopSandbox(of s: HostedSession) {
        guard let name = s.sandbox, stoppingSandboxes[name] == nil,
              !sessions.values.contains(where: { $0.id != s.id && $0.running && $0.sandbox == name }) else { return }
        stoppingSandboxes[name] = []
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let failure: String?
            do { try Sandbox.stop(name); failure = nil } catch { failure = error.localizedDescription }
            self?.queue.async {
                guard let self else { return }
                self.log(failure.map { "sandbox \(name) not stopped: \($0)" } ?? "sandbox \(name) stopped")
                let waiting = self.stoppingSandboxes.removeValue(forKey: name) ?? []
                for start in waiting { start() }
            }
        }
    }

    func log(_ s: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(s)\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
}

/// One connected app/CLI.
final class Client {
    let fd: Int32
    private let queue: DispatchQueue
    private var readSource: DispatchSourceRead?
    private let writer: SocketWriter
    private var decoder = FrameDecoder()
    var attached: Set<UUID> = []
    var onFrame: ((Frame) -> Void)?
    var onClose: (() -> Void)?
    private var closed = false
    /// A client that stops reading gets dropped instead of growing memory without bound.
    static let maxBacklog = 8 * 1024 * 1024
    /// Replays queued by attach, by session: where each ends in the stream and its size. The app attaches
    /// every live session at once on connect, each with up to a ring's worth of replay, so they don't count
    /// toward `maxBacklog`. One per session: memory stays within `maxBacklog` plus what the rings hold.
    private var replays: [UUID: (end: Int, size: Int)] = [:]

    init(fd: Int32, queue: DispatchQueue) {
        self.fd = fd
        self.queue = queue
        writer = SocketWriter(fd: fd, queue: queue)
    }

    func start() {
        let rs = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        rs.setEventHandler { [weak self] in self?.readAvailable() }
        rs.setCancelHandler { [fd] in Darwin.close(fd) }
        readSource = rs
        rs.resume()
    }

    private func readAvailable() {
        var buf = [UInt8](repeating: 0, count: 65536)
        let n = buf.withUnsafeMutableBytes { read(fd, $0.baseAddress, 65536) }
        if n > 0 {
            do {
                let frames = try buf.withUnsafeBytes { try decoder.append(UnsafeRawBufferPointer(rebasing: $0[0..<n])) }
                for f in frames { onFrame?(f) }
            } catch {
                close()
            }
        } else if n == 0 || (errno != EAGAIN && errno != EINTR) {
            close()
        }
    }

    func send(_ bytes: [UInt8]) {
        guard !closed else { return }
        writer.send(bytes)
        checkBacklog()
    }

    func sendReplay(_ bytes: [UInt8], session: UUID) {
        guard !closed else { return }
        writer.send(bytes)
        replays[session] = (writer.written + writer.backlog, bytes.count)
        checkBacklog()
    }

    private func checkBacklog() {
        var credit = 0
        if !replays.isEmpty {
            let written = writer.written
            replays = replays.filter { $0.value.end > written }
            for r in replays.values { credit += min(r.size, r.end - written) }
        }
        if writer.failed || writer.backlog > Self.maxBacklog + credit { close() }
    }

    func close() {
        guard !closed else { return }
        closed = true
        writer.cancel()
        readSource?.cancel()
        readSource = nil
        onClose?()
    }
}
