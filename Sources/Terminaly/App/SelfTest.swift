import CryptoKit
import AppKit
import TerminalyKit

/// `Terminaly --selftest` (set TERMINALY_STATE_DIR to a scratch dir). Exercises the real session host:
/// 1. a session fires the Claude hook command → status needsInput
/// 2. a session without hooks → working, then idle after output stops
/// 3. simulated app relaunch → session still alive in the host, output replayed into a fresh view
/// …and later steps for panes, permissions, worktrees, pausing and swarm workers (see the numbered prints).
@MainActor
enum SelfTest {
    static func run() {
        let store = AppStore.shared
        // Before the test host is spawned: it, and the shells of its sessions, run the fake sbx too.
        if getenv("TERMINALY_SBX") == nil, let fake = fakeSbx() {
            setenv("TERMINALY_SBX", fake, 1)
            let dir = TerminalyPaths.stateDir.appendingPathComponent("fake-sbx").path
            setenv("FAKE_SBX_DIR", dir, 1)
            // sbx takes a while to stop a sandbox: a restart must not start in the middle of it.
            setenv("FAKE_SBX_STOP_DELAY", "1", 1)
        }
        // The same for ideas: a "model" and an "agent" that are shell scripts.
        if let dir = fakeIdeaTools() {
            setenv("TERMINALY_IDEA_POLISH", dir + "/polish", 1)
            setenv("TERMINALY_IDEA_AGENT", dir + "/agent", 1)
        }
        store.connectToHost {
            Task { await steps(store) }
        }
    }

    private static func waitUntil(_ seconds: Double, _ cond: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 10) {
            if cond() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return cond()
    }

    /// Settings → Web → Other machines takes what a person pastes and must keep what a browser sends.
    /// A `voice.json` from before the local engine keeps its key, and the helper's answer is made safe to type.
    private static func voiceChecks() -> Bool {
        let old = try? JSONDecoder().decode(VoiceConfig.self, from: Data(#"{"key":"k","model":"m","language":"ca"}"#.utf8))
        let heard = LocalVoice.parse(Data(#"{"text":" run\u000athe \u001btests","seconds":1.5}"#.utf8))
        return old?.key == "k" && old?.engine == nil && old?.localLanguage == nil
            && old?.currentEngine == "openrouter" && VoiceConfig().currentEngine == "local"
            && heard?.text == "run the tests" && heard?.seconds == 1.5 && heard?.cost == nil
            && LocalVoice.parse(Data("{}".utf8)) == nil && LocalVoice.parse(Data()) == nil
    }

    /// Keys of the browsers and passkeys: what gets in and what stops getting in. A key made here plays the phone.
    private static func webAuthChecks() -> Bool {
        let now = Date(), day: TimeInterval = 86400
        var auth = WebAuth()
        let phone = auth.issue(name: " iPhone\n ", password: "pw", now: now), laptop = auth.issue(name: nil, password: "pw", now: now)
        func enters(_ key: String, _ date: Date, _ password: String = "pw") -> Bool { auth.device(for: key, password: password, now: date) != nil }
        let keys = enters(phone, now) && !enters(phone, now, "other") && !enters(phone + "0", now) && !enters(phone, now + 31 * day)
            && auth.devices.map(\.name) == ["iPhone", "?"] && !auth.devices[0].hash.contains(phone.suffix(64))
        auth.seen(auth.devices[0].id, now: now + 20 * day)
        let slides = enters(phone, now + 31 * day) && !enters(laptop, now + 31 * day)

        let key = P256.Signing.PrivateKey(), origin = "https://mac.example.com", id = Data("credential".utf8)
        func client(_ type: String, _ challenge: String, _ from: String) -> Data {
            Data(#"{"type":"\#(type)","challenge":"\#(challenge)","origin":"\#(from)","crossOrigin":false}"#.utf8)
        }
        func authData(_ host: String = "mac.example.com", flags: UInt8, count: UInt8) -> Data {
            Data(SHA256.hash(data: Data(host.utf8))) + Data([flags, 0, 0, 0, count])
        }
        let point = key.publicKey.rawRepresentation
        let cose = Data([0xA5, 1, 2, 3, 0x26, 0x20, 1, 0x21, 0x58, 0x20]) + point.prefix(32) + Data([0x22, 0x58, 0x20]) + point.suffix(32)
        let made = authData(flags: 0x45, count: 0) + Data(count: 16) + Data([0, UInt8(id.count)]) + id + cose
        func register(_ challenge: String = "c1", _ from: String = origin, _ data: Data = made) -> WebAuth.Passkey? {
            try? WebAuthn.register(clientData: client("webauthn.create", "c1", from), authData: data, challenge: challenge, origin: origin, name: "iPhone")
        }
        guard let passkey = register() else { return false }
        let registers = passkey.id == WebAuthn.encode(id) && passkey.rpID == "mac.example.com" && register("c2") == nil
            && register("c1", "https://evil.example.com") == nil && register("c1", origin, made.dropLast()) == nil
        func verify(_ type: String = "webauthn.get", challenge: String = "c3", from: String = origin, host: String = "mac.example.com",
                    flags: UInt8 = 5, count: UInt8 = 2, with signer: P256.Signing.PrivateKey = key, last: UInt32 = 1) -> UInt32? {
            let c = client(type, challenge, from), a = authData(host, flags: flags, count: count)
            var known = passkey
            known.signCount = last
            guard let signature = try? signer.signature(for: a + Data(SHA256.hash(data: c))) else { return nil }
            return try? WebAuthn.verify(known, clientData: c, authData: a, signature: signature.derRepresentation, challenge: "c3", origin: origin)
        }
        let verifies = verify() == 2 && verify(count: 0, last: 0) == 0
            && [verify("webauthn.create"), verify(challenge: "c4"), verify(from: "https://evil.example.com"), verify(host: "evil.example.com"),
                verify(flags: 1), verify(count: 1), verify(with: P256.Signing.PrivateKey())].allSatisfy { $0 == nil }

        // The first passkey leaves only the browser that added it, which now has an end.
        let was = auth.requiresPasskey
        auth.add(passkey, from: auth.devices[0].id, now: now)
        auth.seen(auth.devices[0].id, now: now + 29 * day)
        let first = !was && auth.requiresPasskey && auth.devices.count == 1 && enters(phone, now + 29 * day) && !enters(phone, now + 31 * day)
        let kept = (try? JSONDecoder().decode(WebAuth.self, from: JSONEncoder().encode(auth))) == auth
        auth.removePasskey(passkey.id)
        let removed = !auth.requiresPasskey && auth.devices.isEmpty

        // A file that cannot be read must not turn the passkeys off.
        defer { try? FileManager.default.removeItem(at: WebAuth.url) }
        let none = !WebAuth.load().requiresPasskey
        try? Data("{".utf8).write(to: WebAuth.url)
        let damaged = WebAuth.load().requiresPasskey && !WebAuth.update { $0.passkeys = [] } && WebAuth.load().damaged
            && WebAuth.reset() && !WebAuth.load().requiresPasskey
        print("0 web sign-in: keys=\(keys) slides=\(slides) registers=\(registers) verifies=\(verifies) first=\(first) kept=\(kept) removed=\(removed) damaged=\(none && damaged)")
        return keys && slides && registers && verifies && first && kept && removed && none && damaged
    }

    private static func webOriginChecks() -> Bool {
        let cases: [(String, String?)] = [
            ("http://Other-Mac:7878/#token=a%2Fb", "http://other-mac:7878"), (" other-mac:7878 ", "http://other-mac:7878"),
            ("https://mac.example.com:443/", "https://mac.example.com"), ("ftp://other-mac", nil), ("", nil),
        ]
        let old = try? JSONDecoder().decode(WebConfig.self, from: Data(#"{"enabled":true,"port":7878,"token":"t"}"#.utf8))
        return cases.allSatisfy { WebConfig.origin(from: $0.0) == $0.1 } && old?.allows(origin: "http://other-mac:7878") == false
    }

    private static func steps(_ store: AppStore) async {
        // 0. Workspaces: legacy migration (when seeded), per-workspace layouts, moving projects.
        if !workspaceChecks(store) { return }
        if !filterChecks() { return finish(false, "sidebar filter") }
        if !broadcastChecks() { return finish(false, "broadcast mentions") }
        if !mcpChecks() { return finish(false, "mcp servers") }
        if !helpChecks() { return finish(false, "help") }
        if !changesChecks() { return finish(false, "show changes") }
        if !toolActivityChecks() { return finish(false, "tool activity") }
        if !pinAndClearChecks() { return finish(false, "pinned order / clear context") }
        if !cronChecks() { return finish(false, "cron schedules") }
        if !ideaChecks() { return finish(false, "ideas") }
        if !webOriginChecks() { return finish(false, "web origins") }
        if !voiceChecks() { return finish(false, "voice") }
        if !webAuthChecks() { return finish(false, "web sign-in") }

        let project = store.addProject(at: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        if let ws = store.selectedWorkspaceID { store.moveProject(project.id, to: ws) }

        // 1. Hook path
        let hook = ClaudeHookInstaller.command(for: "Notification")
        let cmd = "echo '{\"message\":\"selftest ping\"}' | ( \(hook) ); echo SELFTEST_DONE"
        guard let a = store.newSession(preset: Preset(label: "Hook", command: cmd), in: project) else { return finish(false, "create") }
        let hookOK = await waitUntil(5) {
            store.session(a.id)?.status == .needsInput &&
            (store.terminals.view(for: a.id)?.screenText().contains("SELFTEST_DONE") ?? false)
        }
        print("1 hook: status=\(store.session(a.id)?.status.rawValue ?? "nil") ok=\(hookOK)")
        guard hookOK else { return finish(false, "hook path") }

        // 1b. PreToolUse: the session shows what tool it is running, and PostToolUse keeps it
        let pre = ClaudeHookInstaller.command(for: "PreToolUse"), post = ClaudeHookInstaller.command(for: "PostToolUse")
        let toolJSON = #"{"tool_name":"Bash","tool_input":{"command":"npm test\necho more"}}"#
        let toolCmd = "printf '%s' '\(toolJSON)' | ( \(pre) ); echo '{}' | ( \(post) ); read -r x"
        guard let tool = store.newSession(preset: Preset(label: "Tool", command: toolCmd), in: project) else { return finish(false, "create") }
        let showsTool = { store.session(tool.id)?.status == .working && store.session(tool.id)?.activity == "Bash: npm test" }
        var toolOK = await waitUntil(5, showsTool)
        _ = await waitUntil(0.5) { false }  // let PostToolUse arrive
        toolOK = toolOK && showsTool()
        print("1b tool activity: activity=\(store.session(tool.id)?.activity ?? "nil") ok=\(toolOK)")
        store.deleteSession(tool.id)
        guard toolOK else { return finish(false, "tool activity") }

        // 2. Output heuristic
        guard let b = store.newSession(preset: Preset(label: "Loop", command: "for i in 1 2 3 4 5 6; do echo tick $i; sleep 0.3; done"), in: project) else { return finish(false, "create") }
        let sawWorking = await waitUntil(5) { store.session(b.id)?.status == .working }
        let becameIdle = await waitUntil(6) { store.session(b.id)?.status == .idle }
        print("2 heuristic: sawWorking=\(sawWorking) becameIdle=\(becameIdle)")
        guard sawWorking && becameIdle else { return finish(false, "heuristic") }

        // 3. Relaunch survival
        let marker = "PERSIST_\(Int.random(in: 1000...9999))"
        store.terminals.client.sendInput(b.id, Array("echo \(marker)\r".utf8)[...])
        try? await Task.sleep(for: .milliseconds(500))
        var listed: [SessionInfo] = []
        store.terminals.simulateRelaunch { listed = $0 }
        let reattached = await waitUntil(5) {
            store.terminals.view(for: b.id)?.screenText().contains(marker) ?? false
        }
        let alive = listed.first { $0.id == b.id }?.running ?? false
        print("3 relaunch: alive=\(alive) replayed=\(reattached)")
        guard alive && reattached else { return finish(false, "relaunch") }

        // 3b. Send to Sessions: text, then Enter from the host; skipped while a permission is pending.
        let bmarker = "BCAST_\(Int.random(in: 1000...9999))"
        let sent = store.broadcast("echo \(bmarker)x", to: [b.id]).sent == [b.id]
        let ran = await waitUntil(5) { (store.terminals.view(for: b.id)?.screenText().components(separatedBy: "\(bmarker)x").count ?? 0) > 2 }
        let bi = store.sessions.firstIndex { $0.id == b.id }!
        store.sessions[bi].permissionPending = true
        let skippedOK = store.broadcast("echo no", to: [b.id]).skipped == [b.id]
        store.sessions[bi].permissionPending = false
        print("3b broadcast: sent=\(sent) ran=\(ran) skipped=\(skippedOK)")
        guard sent && ran && skippedOK else { return finish(false, "broadcast") }

        // 4. Drag-to-pane placement and zoom
        _ = store.addWorkspace(name: "Panes")
        let root = store.layout.leafIDs[0]
        store.place(b.id, in: root, edge: nil)                 // center: show b
        let centered = store.layout.sessionIDs == [b.id]
        store.place(a.id, in: root, edge: .trailing)           // edge: split, a on the right
        let split = store.layout.leafIDs.count == 2 && store.layout.sessionIDs == [b.id, a.id]
        store.toggleZoom()
        let zoomedOK = store.zoomedLeafID == store.focusedLeafID && store.zoomedLeafID != nil
        store.toggleZoom()
        let right = store.layout.leafIDs[1]
        store.place(b.id, in: right, edge: nil)                // move b: leaves its old pane
        let moved = store.layout.sessionIDs == [b.id] && store.layout.leafIDs.count == 2
        print("4 panes: centered=\(centered) split=\(split) zoom=\(zoomedOK) moved=\(moved)")
        guard centered && split && zoomedOK && moved else { return finish(false, "panes") }

        // 5. Permission dialog answered from the app, and resume command
        let permHook = ClaudeHookInstaller.command(for: "PermissionRequest")
        let permCmd = "echo '{\"session_id\":\"abc-123\",\"tool_name\":\"Bash\"}' | ( \(permHook) ); read -r answer; echo GOT-$answer-END"
        guard let c = store.newSession(preset: Preset(label: "Perm", command: permCmd), in: project) else { return finish(false, "create") }
        let pending = await waitUntil(5) {
            store.session(c.id)?.permissionPending == true && store.session(c.id)?.agentSessionID == "abc-123"
        }
        store.respondToPermission(c.id, allow: true)
        let answered = await waitUntil(5) {
            store.terminals.view(for: c.id)?.screenText().contains("GOT--END") ?? false
        }
        var claude = Session(projectID: project.id, title: "Claude", command: "claude", symbol: "sparkles")
        claude.agentSessionID = "abc-123"
        let resumeOK = claude.resumeCommand == "claude --resume abc-123"
        claude.agentSessionID = "x; rm -rf ~"
        let sanitized = claude.resumeCommand == "claude --resume xrm-rf"
        print("5 permission: pending=\(pending) answered=\(answered) resume=\(resumeOK) sanitized=\(sanitized)")
        guard pending && answered && resumeOK && sanitized else { return finish(false, "permission") }

        // 5b. Clear Context: the command arrives as a line (text, then Enter), and the new conversation
        // id the agent reports while staying idle reaches the app, so resume uses it.
        let startHook = ClaudeHookInstaller.command(for: "SessionStart")
        let clearCmd = "echo '{\"session_id\":\"conv-1\"}' | ( \(startHook) ); read -r line; echo GOT-$line-END; "
            + "echo '{\"session_id\":\"conv-2\"}' | ( \(startHook) ); sleep 30"
        guard let cc = store.newSession(preset: Preset(label: "Clear", command: clearCmd), in: project) else { return finish(false, "create") }
        let firstID = await waitUntil(5) { store.session(cc.id)?.status == .idle && store.session(cc.id)?.agentSessionID == "conv-1" }
        store.terminals.sendLine(cc.id, "/clear")
        let cleared = await waitUntil(5) {
            (store.terminals.view(for: cc.id)?.screenText().contains("GOT-/clear-END") ?? false)
                && store.session(cc.id)?.agentSessionID == "conv-2"
        }
        print("5b clear context: firstID=\(firstID) newID=\(cleared)")
        store.stop(cc.id)
        guard firstID && cleared else { return finish(false, "clear context") }

        // 6. Switching sessions in one pane shows exactly the selected terminal, on top
        _ = store.addWorkspace(name: "Switch")
        store.show(a.id)
        try? await Task.sleep(for: .milliseconds(400))
        store.show(b.id)
        try? await Task.sleep(for: .milliseconds(400))
        store.show(a.id)
        try? await Task.sleep(for: .milliseconds(600))
        let visible = visibleTerminals()
        let switched = visible.map(\.sessionID) == [a.id]
        print("6 switch: visible=\(visible.map { $0.sessionID == a.id ? "a" : $0.sessionID == b.id ? "b" : "?" }) ok=\(switched)")
        guard switched else { return finish(false, "switch") }

        // 6b. Next session needing input: jumps across workspaces, to a session in no pane
        let home = store.selectedWorkspaceID
        let attnDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tly-attn-\(Int.random(in: 1000...9999))")
        try? FileManager.default.createDirectory(at: attnDir, withIntermediateDirectories: true)
        let attnWS = store.addWorkspace(name: "Attention")
        let attnProject = store.addProject(at: attnDir)
        let askCmd = "echo '{\"message\":\"selftest ask\"}' | ( \(hook) ); read -r x"
        guard let d = store.newSession(preset: Preset(label: "Ask", command: askCmd), in: attnProject) else { return finish(false, "create") }
        let asking = await waitUntil(5) { store.session(d.id)?.status == .needsInput }
        store.layout = store.layout.clearing(d.id)
        if let home { store.selectWorkspace(home) }
        store.show(b.id)
        var reached = false
        for _ in 0..<store.sessions.count where !reached {
            store.focusNextAttention()
            reached = store.selectedSessionID == d.id
        }
        let jumped = reached && store.selectedWorkspaceID == attnWS.id && store.layout.leaf(showing: d.id) != nil
        print("6b attention: asking=\(asking) jumped=\(jumped)")
        store.removeProject(attnProject)
        if let home { store.selectWorkspace(home) }
        store.deleteWorkspace(attnWS.id)
        try? FileManager.default.removeItem(at: attnDir)
        guard asking && jumped else { return finish(false, "attention") }

        // 7. Worktree session: own folder and branch; removal keeps the branch
        let repo = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tly-repo-\(Int.random(in: 1000...9999))")
        try? FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try? "hi\n".write(to: repo.appendingPathComponent("README"), atomically: true, encoding: .utf8)
        _ = try? await Git.run(["init", "-q", "-b", "main"], in: repo.path)
        _ = try? await Git.run(["add", "."], in: repo.path)
        _ = try? await Git.run(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "-m", "init"], in: repo.path)
        let repoProject = store.addProject(at: repo)
        var wtOK = false, rejectedEmpty = false, removed = false, branchKept = false
        do {
            let s = try await store.newWorktreeSession(preset: Preset(label: "WT", command: "pwd; git branch --show-current"),
                                                         in: repoProject, branch: "feat/self test")
            let expected = Git.worktreePath(repo: repo.path, branch: "feat/self-test")
            wtOK = await waitUntil(5) {
                let text = store.terminals.view(for: s!.id)?.screenText() ?? ""
                return text.contains("feat/self-test") && text.contains(URL(fileURLWithPath: expected).lastPathComponent)
            } && s?.branch == "feat/self-test"
            do { _ = try await store.newWorktreeSession(preset: Preset(label: "WT", command: ""), in: repoProject, branch: " ") }
            catch { rejectedEmpty = true }
            try await store.removeWorktree(of: s!.id)
            removed = !FileManager.default.fileExists(atPath: expected) && store.session(s!.id) == nil
            branchKept = (try? await Git.run(["show-ref", "--verify", "refs/heads/feat/self-test"], in: repo.path)) != nil
        } catch {
            print("7 worktree error: \(error.localizedDescription)")
        }
        try? FileManager.default.removeItem(at: repo)
        try? FileManager.default.removeItem(at: repo.deletingLastPathComponent().appendingPathComponent(repo.lastPathComponent + ".worktrees"))
        print("7 worktree: started=\(wtOK) rejectEmpty=\(rejectedEmpty) removed=\(removed) branchKept=\(branchKept)")
        guard wtOK && rejectedEmpty && removed && branchKept else { return finish(false, "worktree") }

        // 8. Pause: the whole tree (shell + busy child) stops using CPU, and continues afterwards.
        guard let busy = store.newSession(preset: Preset(label: "Busy", command: "yes > /dev/null"), in: project) else { return finish(false, "create") }
        try? await Task.sleep(for: .milliseconds(800))
        store.pause(busy.id)
        let paused = await waitUntil(3) { store.session(busy.id)?.status == .paused }
        let t0 = await cpuTime(store, busy.id)
        try? await Task.sleep(for: .milliseconds(600))
        let t1 = await cpuTime(store, busy.id)
        store.unpause(busy.id)
        let continued = await waitUntil(3) { store.session(busy.id)?.status != .paused }
        try? await Task.sleep(for: .milliseconds(600))
        let t2 = await cpuTime(store, busy.id)
        let still = t1 < t0 + 50_000_000, burning = t2 > t1 + 200_000_000
        print("8 pause: paused=\(paused) still=\(still) continued=\(continued) burning=\(burning)")
        guard paused && still && continued && burning else { return finish(false, "pause") }

        // 9. Swarm: a session started from inside another one (`tly new`) is adopted as its worker,
        // its prompt reaches the command, and a turn has a result.
        let stop = ClaudeHookInstaller.command(for: "Stop")
        let agent = "f() { echo \"{\\\"last_assistant_message\\\":\\\"A:$1\\\"}\" | ( \(stop) ); }; f"
        let created = await tly(["new", "--cwd", project.path, "--command", agent, "--prompt", "swarm", "--title", "Worker"],
                                parent: busy.id)
        let worker = UUID(uuidString: created.out)
        let adopted = await waitUntil(5) {
            guard let s = store.session(worker) else { return false }
            return s.parentID == busy.id && s.title == "Worker" && s.projectID == project.id
        }
        _ = await tly(["wait", created.out, "--timeout", "10"])
        let answer = await tly(["result", created.out]).out
        let nested = await tly(["new", "--cwd", project.path], parent: worker)
        let asked = await tly(["ask", busy.id.uuidString, "x", "--timeout", "1"])
        // `ask` must not type into a session showing a permission dialog: Enter would accept it.
        let dialogCmd = "echo '{\"tool_name\":\"Bash\"}' | ( \(permHook) ); read -r answer; echo GOT-$answer-END"
        guard let dialog = store.newSession(preset: Preset(label: "Dialog", command: dialogCmd), in: project) else { return finish(false, "create") }
        _ = await waitUntil(5) { store.session(dialog.id)?.status == .needsInput }
        let refused = await tly(["ask", dialog.id.uuidString, "yes", "--timeout", "2"])
        try? await Task.sleep(for: .milliseconds(400))
        let untouched = !(store.terminals.view(for: dialog.id)?.screenText().contains("GOT-") ?? true)
        // The limit set in Settings applies to a host that is already running.
        let previous = DaemonConfig.load()
        try? DaemonConfig(maxWorkers: 1).save()
        let overLimit = await tly(["new", "--cwd", project.path], parent: busy.id)
        try? previous.save()
        let skills = TerminalyPaths.stateDir.appendingPathComponent("selftest-skills")
        try? SkillInstaller.swarm.install(in: skills)
        let skillOK = SkillInstaller.swarm.state(in: skills) == .current
        try? SkillInstaller.swarm.uninstall(in: skills)
        let skillGone = SkillInstaller.swarm.state(in: skills) == .missing
        try? OpenCodePluginInstaller.install(in: skills)
        let pluginOK = OpenCodePluginInstaller.state(in: skills) == .current
        try? OpenCodePluginInstaller.uninstall(in: skills)
        let pluginGone = OpenCodePluginInstaller.state(in: skills) == .missing
        // Codex hooks go next to the user's own, which must survive installing and removing ours.
        let codexFile = skills.appendingPathComponent("hooks.json")
        try? FileManager.default.createDirectory(at: skills, withIntermediateDirectories: true)
        try? #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"true"}]}]}}"#.write(to: codexFile, atomically: true, encoding: .utf8)
        try? CodexHookInstaller.install(in: skills)
        let codexText = (try? String(contentsOf: codexFile, encoding: .utf8)) ?? ""
        let codexOK = CodexHookInstaller.isInstalled(in: skills) && codexText.contains("PermissionRequest") && codexText.contains(#""true""#)
        try? CodexHookInstaller.uninstall(in: skills)
        let codexAfter = (try? String(contentsOf: codexFile, encoding: .utf8)) ?? ""
        let codexGone = !CodexHookInstaller.isInstalled(in: skills) && codexAfter.contains(#""true""#)
            && AgentResume.command(for: "codex", agentSessionID: "abc-1") == "codex resume abc-1"
        // Show Swarm keeps the previous layout (also when run twice) and Back to Layout restores it.
        let before = store.layout
        store.showSwarm(busy.id)
        store.showSwarm(busy.id)
        let grid = store.canRestoreLayoutBeforeSwarm && store.layout.sessionIDs.contains { $0 == worker }
        store.restoreLayoutBeforeSwarm()
        let restored = grid && store.layout == before && !store.canRestoreLayoutBeforeSwarm
        let askRefused = refused.code == 2 && untouched
        print("9 swarm: layoutBack=\(restored) adopted=\(adopted) result=\(answer == "A:swarm") noNesting=\(nested.code != 0) askTimeout=\(asked.code == 3) askRefused=\(askRefused) limit=\(overLimit.code != 0) skill=\(skillOK && skillGone) plugin=\(pluginOK && pluginGone) codex=\(codexOK && codexGone)")
        guard restored && adopted && answer == "A:swarm" && nested.code != 0 && asked.code == 3 && askRefused && overLimit.code != 0
                && skillOK && skillGone && pluginOK && pluginGone && codexOK && codexGone else { return finish(false, "swarm") }

        // 9b. A session's workers follow it: they stop and are archived with it, and deleting it deletes
        // them and their worktrees, except a worktree with uncommitted changes, which stays with its session.
        // The CLI reports the repository as git names it (`/private/var/…`): the project must use the same path.
        let teamDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tly-team-\(Int.random(in: 1000...9999))")
        try? FileManager.default.createDirectory(at: teamDir, withIntermediateDirectories: true)
        let team = URL(fileURLWithPath: realpath(teamDir.path, nil).map { String(cString: $0) } ?? teamDir.path)
        try? "hi\n".write(to: team.appendingPathComponent("README"), atomically: true, encoding: .utf8)
        _ = try? await Git.run(["init", "-q", "-b", "main"], in: team.path)
        _ = try? await Git.run(["add", "."], in: team.path)
        _ = try? await Git.run(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "-m", "init"], in: team.path)
        let teamProject = store.addProject(at: team)
        guard let boss = store.newSession(preset: Preset(label: "Boss", command: "sleep 300"), in: teamProject) else { return finish(false, "create") }
        _ = await waitUntil(5) { store.terminals.isRunning(boss.id) }
        var members: [UUID] = []
        for branch in ["clean", "dirty"] {
            let w = await tly(["new", "--cwd", team.path, "--command", "sleep 300", "--worktree", branch], parent: boss.id)
            if let id = UUID(uuidString: w.out) { members.append(id) }
        }
        let adoptedAll = await waitUntil(5) {
            members.allSatisfy { store.session($0)?.parentID == boss.id && store.session($0)?.worktreePath != nil }
        }
        guard members.count == 2 && adoptedAll else { return finish(false, "workers follow: adopt") }
        let all = [boss.id] + members
        store.stop(boss.id)
        let stopped = all.allSatisfy { !store.terminals.isRunning($0) && store.session($0)?.status == .exited }
        // With no saved conversation there is nothing to resume: only the parent comes back.
        store.restart(boss.id)
        let bossBack = await waitUntil(5) { store.terminals.isRunning(boss.id) }
        let started = bossBack && members.allSatisfy { !store.terminals.isRunning($0) }
        store.archive(boss.id)
        let archived = all.allSatisfy { store.session($0)?.archived == true }
        store.show(boss.id)
        let unarchived = all.allSatisfy { store.session($0)?.archived == false }
        let dirtyPath = store.session(members[1])?.worktreePath ?? ""
        let cleanPath = store.session(members[0])?.worktreePath ?? ""
        try? "wip\n".write(toFile: dirtyPath + "/wip.txt", atomically: true, encoding: .utf8)
        let keptWorkers = await store.deleteWithWorkers(boss.id)
        let deleted = keptWorkers == 1 && store.session(boss.id) == nil && store.session(members[0]) == nil
            && !FileManager.default.fileExists(atPath: cleanPath)
        let survivor = store.session(members[1]).map { $0.parentID == nil } == true
            && FileManager.default.fileExists(atPath: dirtyPath + "/wip.txt")
        try? FileManager.default.removeItem(at: team)
        try? FileManager.default.removeItem(at: team.deletingLastPathComponent().appendingPathComponent(team.lastPathComponent + ".worktrees"))
        print("9b workers follow: stopped=\(stopped) started=\(started) archived=\(archived) unarchived=\(unarchived) deleted=\(deleted) survivor=\(survivor)")
        guard stopped && started && archived && unarchived && deleted && survivor else { return finish(false, "workers follow") }

        // 9c. Sandbox session (fake sbx): the host keeps its sandbox; started again it reopens that sandbox
        // instead of making another; once the sandbox is gone it refuses to start; adopting keeps the name.
        if !(await sandboxChecks(store, project: project)) { return finish(false, "sandbox") }

        // 9d. Scheduled tasks: the host runs a one-off at its time as a session with the task's id, which the
        // app adopts; running it again restarts that same session; on/off and delete reach the app as events.
        if !(await cronRunChecks(store)) { return finish(false, "scheduled tasks") }

        // 9e. What the web page asks of the app (`tly web` cannot write state.json): a note in the state
        // folder deletes a saved session and adds a project, and the app picks it up by itself.
        if !(await webChangesChecks(store, project: project)) { return finish(false, "web changes") }

        // 9g. Shells in no project: started here or adopted from the home folder, listed in every workspace.
        if !(await homeShellChecks(store)) { return finish(false, "home shell") }

        // 9f. Ideas: the host has the model polish one (a brief, or its questions), launches it as a session
        // with the idea's id in a worktree on its own branch, which the app adopts in the idea's project.
        if !(await ideaRunChecks(store)) { return finish(false, "ideas") }

        // 10. Reconnecting with several sessions whose replay buffers are full: the app attaches them all at
        // once and the replies (2 MB each) pile up past the host's backlog limit before it reads them.
        // Replays must not get the app dropped, or every session shows as exited.
        // The sessions fill their buffers while the app is away: fed live, 14 MB take the app minutes.
        store.terminals.client.disconnect()
        let flood = "yes 'Terminaly replay backlog line 0123456789 0123456789' | head -c 2300000; echo; echo FLOOD_DONE; sleep 120"
        var floods: [String] = []
        for _ in 0..<6 {
            let f = await tly(["new", "--no-parent", "--cwd", project.path, "--command", flood])
            guard f.code == 0 else { return finish(false, "create") }
            floods.append(f.out)
        }
        let flooded = await tly(["wait"] + floods + ["--timeout", "30"]).code == 0
        store.terminals.simulateRelaunch { _ in }
        let ids = floods.compactMap(UUID.init(uuidString:))
        let replayed = await waitUntil(20) {
            ids.count == floods.count
                && ids.allSatisfy { store.terminals.view(for: $0)?.screenText().contains("FLOOD_DONE") ?? false }
        }
        try? await Task.sleep(for: .milliseconds(500))
        let kept = ids.allSatisfy { store.terminals.isRunning($0) && store.session($0)?.status != .exited }
        print("10 replay backlog: flooded=\(flooded) replayed=\(replayed) kept=\(kept)")
        guard flooded && replayed && kept else { return finish(false, "replay backlog") }

        // 11. Restarting the host from the app: the old one goes with its sessions and a new one takes over.
        let pidBefore = hostPID()
        await withCheckedContinuation { cont in store.restartHost { _ in cont.resume() } }
        let ended = ids.allSatisfy { !store.terminals.isRunning($0) }
        let none = await liveSessions(store).isEmpty
        guard let fresh = store.newSession(preset: Preset(label: "Fresh", command: "echo NEW_HOST; sleep 30"), in: project) else { return finish(false, "create") }
        let works = await waitUntil(5) { store.terminals.view(for: fresh.id)?.screenText().contains("NEW_HOST") ?? false }
        let pidAfter = hostPID()
        // The app started the old host, so it stays as a zombie (no executable) until the app quits.
        let gone = await waitUntil(5) {
            var path = [CChar](repeating: 0, count: 4096)
            return proc_pidpath(pidBefore, &path, 4096) <= 0
        }
        let replaced = pidBefore > 0 && pidAfter > 0 && pidAfter != pidBefore && gone
        print("11 restart host: replaced=\(replaced) ended=\(ended) empty=\(none) works=\(works)")
        guard replaced && ended && none && works else { return finish(false, "restart host") }

        // 11b. The same, asked from the web page: a note in the state folder, which the app takes. A note
        // nobody took in time (its bridge died) is dropped without restarting anything.
        WebChanges.update { $0.restartAt = Date() }
        let again = await waitUntil(8) { let pid = hostPID(); return pid > 0 && pid != pidAfter && !store.terminals.isRunning(fresh.id) }
        let taken = await waitUntil(2) { !FileManager.default.fileExists(atPath: WebChanges.url.path) }
        _ = await waitUntil(5) { store.terminals.client.isConnected }
        let pidWeb = hostPID()
        WebChanges.update { $0.restartAt = Date(timeIntervalSinceNow: -60) }
        let dropped = await waitUntil(3) { !FileManager.default.fileExists(atPath: WebChanges.url.path) }
        try? await Task.sleep(for: .milliseconds(500))
        let hostKept = hostPID() == pidWeb
        print("11b restart host from the web: restarted=\(again) taken=\(taken) staleDropped=\(dropped) hostKept=\(hostKept)")
        guard again && taken && dropped && hostKept else { return finish(false, "restart host from the web") }

        // 12. A hung host (stopped: it still accepts connections, never replies): a new session must not
        // sit in Starting, and restarting the host must replace it even though it never runs `shutdown`.
        guard let hungPID = store.terminals.client.hostPID, hungPID == pidWeb else { return finish(false, "host pid") }
        TerminalRegistry.replyTimeout = 1.5
        kill(hungPID, SIGSTOP)
        let timeoutsBefore = store.hostTimeouts
        guard let stuck = store.newSession(preset: Preset(label: "Stuck", command: "echo NEVER"), in: project) else { return finish(false, "create") }
        let gaveUp = await waitUntil(5) { store.session(stuck.id)?.status == .exited && store.hostTimeouts > timeoutsBefore }
        await withCheckedContinuation { cont in store.restartHost { _ in cont.resume() } }
        TerminalRegistry.replyTimeout = 8
        let killed = await waitUntil(3) {
            var path = [CChar](repeating: 0, count: 4096)
            return proc_pidpath(hungPID, &path, 4096) <= 0
        }
        guard let after = store.newSession(preset: Preset(label: "After", command: "echo AFTER_HUNG; sleep 30"), in: project) else { return finish(false, "create") }
        let recovered = await waitUntil(5) { store.terminals.view(for: after.id)?.screenText().contains("AFTER_HUNG") ?? false }
        let newPID = store.terminals.client.hostPID ?? 0
        print("12 hung host: gaveUp=\(gaveUp) killed=\(killed) recovered=\(recovered) newHost=\(newPID != hungPID && newPID > 0)")
        guard gaveUp && killed && recovered && newPID != hungPID && newPID > 0 else {
            kill(hungPID, SIGKILL)
            return finish(false, "hung host")
        }

        finish(true, "")
    }

    private static func sandboxChecks(_ store: AppStore, project: Project) async -> Bool {
        await withCheckedContinuation { cont in store.refreshSandboxAvailability { cont.resume() } }
        guard store.sandboxesAvailable, let sbxDir = ProcessInfo.processInfo.environment["FAKE_SBX_DIR"] else {
            print("9c sandbox: sbx not available (fake sbx not found)")
            return false
        }
        guard let s = store.newSandboxSession(agent: "claude", in: project), let name = s.sandbox else { return false }
        let made = await waitUntil(5) {
            FileManager.default.fileExists(atPath: sbxDir + "/" + name) && store.terminals.isRunning(s.id)
        }
        let hostInfo = await liveSessions(store).first { $0.id == s.id }
        let kept = hostInfo?.sandbox == name && s.title == "Claude"
        let listed = (try? await Task.detached { [query = store.sandboxQuery(for: project)] in
            try AppStore.projectSandboxes(query)
        }.value)?.map { "\($0.info.name) \($0.sessionID == s.id)" } == ["\(name) true"]
        store.stop(s.id)
        store.restart(s.id)
        let back = await waitUntil(5) { store.terminals.isRunning(s.id) }
        let reopenInfo = await liveSessions(store).first { $0.id == s.id }
        let reopened = back && reopenInfo?.command == Sandbox.reopenCommand(name: name) && reopenInfo?.sandbox == name
        // Stopping the session stops the sandbox, which takes a while; the restart waited for it.
        try? await Task.sleep(for: .seconds(2.5))
        let boxes = (try? Sandbox.list()) ?? []
        let one = boxes.map(\.name) == [name] && boxes.first?.status == "running" && store.terminals.isRunning(s.id)
        // Gone: the session must not start (sbx run NAME would fail, or make a new one).
        store.stop(s.id)
        try? Sandbox.remove(name)
        store.restart(s.id)
        let refused = await waitUntil(5) {
            store.session(s.id)?.status == .exited
                && (store.terminals.view(for: s.id)?.screenText().contains("no longer exists") ?? false)
        } && !store.terminals.isRunning(s.id) && ((try? Sandbox.list())?.isEmpty ?? false)
        store.deleteSession(s.id)
        // A session someone else started in a sandbox (`tly new --sandbox`, the web) keeps its name here.
        let other = SessionInfo(id: UUID(), command: Sandbox.reopenCommand(name: "box-1"), cwd: project.path, pid: 0,
                                running: true, status: "idle", exitCode: nil, createdAt: Date(), sandbox: "box-1")
        store.adopt(other)
        let adopted = store.session(other.id)?.sandbox == "box-1" && store.session(other.id)?.isSandboxed == true
            && store.offersClearContext(store.session(other.id)!) == false
        store.deleteSession(other.id)
        print("9c sandbox: made=\(made) kept=\(kept) listed=\(listed) reopened=\(reopened) one=\(one) refused=\(refused) adopted=\(adopted)")
        return made && kept && listed && reopened && one && refused && adopted
    }

    /// `scripts/fake-sbx` of the source tree the test binary was built in (`.build/debug/Terminaly`).
    private static func fakeSbx() -> String? {
        var dir = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
        while let d = dir, d.path != "/" {
            let candidate = d.appendingPathComponent("scripts/fake-sbx").path
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
            dir = d.deletingLastPathComponent()
        }
        return nil
    }

    /// Runs the `tly` CLI as a session would (`parent` = the session it runs in).
    private static func tly(_ args: [String], parent: UUID? = nil) async -> (out: String, code: Int32) {
        await withCheckedContinuation { cont in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: DaemonClient.tlyPath)
                p.arguments = args
                var env = ProcessInfo.processInfo.environment
                env["TERMINALY_SESSION_ID"] = parent?.uuidString
                p.environment = env
                let out = Pipe()
                p.standardOutput = out
                p.standardError = Pipe()
                guard (try? p.run()) != nil else { return cont.resume(returning: ("", -1)) }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: (String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
                                        p.terminationStatus))
            }
        }
    }

    /// The host logs its pid when it starts listening.
    private static func hostPID() -> pid_t {
        let log = (try? String(contentsOfFile: TerminalyPaths.log, encoding: .utf8)) ?? ""
        let line = log.split(separator: "\n").last { $0.contains("listening on") } ?? ""
        return pid_t(line.split(separator: " ").last ?? "") ?? 0
    }

    private static func liveSessions(_ store: AppStore) async -> [SessionInfo] {
        await withCheckedContinuation { cont in
            store.terminals.client.request(Message(type: "list")) { reply in
                cont.resume(returning: (reply.sessions ?? []).filter(\.running))
            }
        }
    }

    private static func cpuTime(_ store: AppStore, _ id: UUID) async -> UInt64 {
        await withCheckedContinuation { cont in
            store.terminals.client.request(Message(type: "stats")) { reply in
                cont.resume(returning: reply.usage?.first { $0.id == id }?.usage.cpuTime ?? 0)
            }
        }
    }

    private static func workspaceChecks(_ store: AppStore) -> Bool {
        if let legacy = ProcessInfo.processInfo.environment["SELFTEST_EXPECT_LEGACY_PROJECTS"] {
            let migrated = store.workspaces.count == 1 && store.workspaces[0].name == "Personal"
                && store.projects.count == Int(legacy)
                && store.projects.allSatisfy { $0.workspaceID == store.workspaces[0].id }
            print("0 migration: workspaces=\(store.workspaces.map(\.name)) projects=\(store.projects.count) ok=\(migrated)")
            guard migrated else { finish(false, "migration"); return false }
        }
        let home = store.selectedWorkspaceID!
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        let p = store.addProject(at: tmp)
        store.split(.horizontal)                      // home layout: 2 panes
        let homeLeaves = store.layout.leafIDs.count
        let work = store.addWorkspace(name: "Work")    // switches; fresh layout
        let freshLayout = store.layout.leafIDs.count == 1
        store.moveProject(p.id, to: work.id)
        let moved = store.visibleProjects.contains { $0.id == p.id }
        store.selectWorkspace(home)
        let restored = store.layout.leafIDs.count == homeLeaves && homeLeaves == 2
        let gone = !store.visibleProjects.contains { $0.id == p.id }
        store.renameWorkspace(work.id, to: "  Trabajo  ")
        let renamed = store.workspaces.first { $0.id == work.id }?.name == "Trabajo"
        store.closePane()
        store.deleteWorkspace(work.id)
        let heir = store.project(p.id)?.workspaceID == home && store.workspaces.count >= 1
        let ok = freshLayout && moved && restored && gone && renamed && heir
        print("0 workspaces: fresh=\(freshLayout) moved=\(moved) restored=\(restored) hidden=\(gone) renamed=\(renamed) heir=\(heir)")
        store.removeProject(store.project(p.id)!)
        if !ok { finish(false, "workspaces") }
        return ok
    }

    /// Sidebar filter: text in name/project/branch, status, parents and workers kept together.
    /// One-line summaries of PreToolUse hooks.
    private static func cronChecks() -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Madrid")!
        func date(_ text: String) -> Date {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = cal.timeZone
            f.dateFormat = "yyyy-MM-dd HH:mm"
            return f.date(from: text)!
        }
        // 2026-12-04 is a Friday.
        let from = date("2026-12-04 10:07")
        let cases: [(String, String?)] = [
            ("* * * * *", "2026-12-04 10:08"),
            ("*/15 * * * *", "2026-12-04 10:15"),
            ("0 9 * * *", "2026-12-05 09:00"),
            ("30 8 * * 1-5", "2026-12-07 08:30"),
            ("0 10 * * 0", "2026-12-06 10:00"),
            ("0 10 * * 7", "2026-12-06 10:00"),
            ("0 9 1 * *", "2027-01-01 09:00"),
            ("0 0 29 2 *", "2028-02-29 00:00"),
            ("0 12 15 * 1", "2026-12-07 12:00"),       // both day fields restricted: either one
            ("5,35 8-18/2 * * *", "2026-12-04 10:35"),
            ("7 10 * * *", "2026-12-05 10:07"),         // strictly after
            ("60 * * * *", nil), ("* * *", nil), ("a * * * *", nil), ("*/0 * * * *", nil), ("5-1 * * * *", nil),
        ]
        var ok = true
        for (expr, want) in cases {
            let got = CronExpression(expr)?.next(after: from, calendar: cal)
            if got != want.map(date) {
                print("0 cron: \(expr) → \(String(describing: got)), wanted \(want ?? "invalid")")
                ok = false
            }
        }
        let at = CronJob.parseAt("09:00", now: from, calendar: cal) == date("2026-12-05 09:00")
            && CronJob.parseAt("11:30", now: from, calendar: cal) == date("2026-12-04 11:30")
            && CronJob.parseAt("2026-12-24 18:00", now: from, calendar: cal) == date("2026-12-24 18:00")
            && CronJob.parseAt("soon", now: from, calendar: cal) == nil
        let inOK = CronJob.parseIn("1h30m", now: from) == from.addingTimeInterval(5400)
            && CronJob.parseIn("90s", now: from) == from.addingTimeInterval(90) && CronJob.parseIn("2", now: from) == nil
        var once = CronJob(folder: "/tmp", title: "t", purpose: "p", at: from.addingTimeInterval(60), command: "true")
        let pending = once.next(after: from) == once.at
        once.lastRun = from
        let spent = once.next(after: from) == nil
        let invalid = CronJob(folder: "/tmp", title: "t", purpose: "p", command: "true").problem != nil
            && CronJob(folder: "/tmp", title: "t", purpose: "p", schedule: "* * * * *", command: "").problem != nil
        let words = CronSummary.text(for: "*/5 * * * *") != "*/5 * * * *" && CronSummary.text(for: "1 2 3 4 5") == "1 2 3 4 5"
        print("0 cron: schedules=\(ok) at=\(at) in=\(inOK) oneOff=\(pending && spent) invalid=\(invalid) words=\(words)")
        return ok && at && inOK && pending && spent && invalid && words
    }

    private static func cronRunChecks(_ store: AppStore) async -> Bool {
        let folder = TerminalyPaths.stateDir.appendingPathComponent("selftest-cron").resolvingSymlinksInPath()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let project = store.addProject(at: folder)
        let added = await tly(["cron", "add", "--cwd", folder.path, "--title", "Selftest task", "--purpose", "prove a task runs",
                               "--in", "2s", "--command", "echo CRON_$((6*7)); sleep 30"])
        let listed = await waitUntil(3) { store.crons(in: project).count == 1 }
        guard added.code == 0, listed, let job = store.crons(in: project).first else {
            print("9d cron: add failed code=\(added.code) listed=\(listed) out=\(added.out)")
            return false
        }
        // It runs: a session with the task's id and title, in the task's project.
        let ran = await waitUntil(8) { store.terminals.view(for: job.id)?.screenText().contains("CRON_42") ?? false }
        let session = store.session(job.id)
        let adopted = session?.projectID == project.id && session?.title == "Selftest task"
        let spent = await waitUntil(3) { store.crons(in: project).first.map { !$0.enabled && $0.runs == 1 && $0.nextRun == nil } ?? false }
        // Its time has passed: it cannot be turned on again, only run.
        store.setCron(job.id, enabled: true)
        let refused = await waitUntil(3) { store.cronError != nil } && store.crons(in: project).first?.enabled == false
        // Run now, once the first run sits idle: the same session, started again.
        _ = await waitUntil(6) { store.session(job.id)?.status == .idle }
        store.runCron(job.id)
        let again = await waitUntil(8) { store.crons(in: project).first?.runs == 2 }
        let one = store.sessions.filter { $0.projectID == project.id }.count == 1 && store.terminals.isRunning(job.id)
        // A recurring one: off, on (it gets a next run), deleted.
        let rec = await tly(["cron", "add", "--cwd", folder.path, "--title", "Yearly", "--purpose", "p", "--schedule", "0 0 1 1 *",
                             "--command", "true", "--disabled"])
        _ = await waitUntil(3) { store.crons(in: project).count == 2 }
        let yearly = store.crons(in: project).first { $0.title == "Yearly" }
        let off = yearly?.enabled == false && yearly?.nextRun == nil
        if let yearly { store.setCron(yearly.id, enabled: true) }
        let on = await waitUntil(3) { store.crons(in: project).first { $0.title == "Yearly" }?.nextRun != nil }
        // A run does not stay open: a command that fails ends its session and the task says so; an agent
        // is hung up when its turn ends (its Stop hook), long before this one's sleep; --keep-open stays.
        func runOnce(_ title: String, _ command: String, keep: Bool = false) async -> CronJob? {
            _ = await tly(["cron", "add", "--cwd", folder.path, "--title", title, "--purpose", "p", "--schedule", "0 0 1 1 *",
                           "--command", command] + (keep ? ["--keep-open"] : []))
            _ = await waitUntil(3) { store.crons(in: project).contains { $0.title == title } }
            guard let j = store.crons(in: project).first(where: { $0.title == title }) else { return nil }
            store.runCron(j.id)
            _ = await waitUntil(5) { store.crons(in: project).first { $0.id == j.id }?.runs == 1 }
            return j
        }
        func exited(_ j: CronJob?, within seconds: Double) async -> Bool {
            guard let j else { return false }
            return await waitUntil(seconds) { store.session(j.id)?.status == .exited }
        }
        let failing = await runOnce("Fails", "exit 3")
        let failingExited = await exited(failing, within: 6)
        let failureShown = await waitUntil(3) { store.crons(in: project).first { $0.title == "Fails" }?.lastError?.contains("status 3") ?? false }
        let failed = failingExited && failureShown
        let stop = "curl -s -o /dev/null -X POST -H \"X-Terminaly-Token: $TERMINALY_HOOK_TOKEN\" -d '{}' "
            + "http://127.0.0.1:$TERMINALY_HOOK_PORT/hook/$TERMINALY_SESSION_ID/Stop; sleep 30"
        let hungUp = await exited(await runOnce("Agent", stop), within: 8)
        let kept = await runOnce("Kept", "true", keep: true)
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        let stays = kept.map { store.terminals.isRunning($0.id) } ?? false
        if let kept { store.stop(kept.id) }
        for j in store.crons(in: project) { store.removeCron(j.id) }
        let removed = await waitUntil(3) { store.crons(in: project).isEmpty }
        store.stop(job.id)
        print("9d cron: ran=\(ran) adopted=\(adopted) spent=\(spent) refused=\(refused) again=\(again) oneSession=\(one) recurring=\(rec.code == 0 && off && on) failed=\(failed) hungUp=\(hungUp) keepOpen=\(stays) removed=\(removed)")
        return ran && adopted && spent && refused && again && one && rec.code == 0 && off && on && failed && hungUp && stays && removed
    }

    /// Stand-ins for the model that polishes an idea and the agent that builds it.
    private static func fakeIdeaTools() -> String? {
        let dir = TerminalyPaths.stateDir.appendingPathComponent("fake-idea")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let scripts = [
            // The prompt is the last argument: before it, the flag that names or resumes the conversation.
            "polish": "#!/bin/sh\nfor a; do p=$a; done\necho \"$1\" >> \"$(dirname \"$0\")/polish.args\"\ncase \"$p\" in *'now says'*) printf 'Goal: built as told.\\nCheck: true\\n';; *vague*) printf 'QUESTIONS\\n1. Which one?\\n2. What colour?\\n';; *) printf 'Goal: built.\\nCheck: true\\n';; esac\n",
            // Commits its prompt and reports through the hook, as an agent ending its turn; or, told to
            // "trust", asks at its terminal and says nothing, as an agent that is not up yet.
            "agent": "#!/bin/sh\ncase \"$1\" in *trust*) printf 'Trust this folder?'; sleep 30; exit;; esac\nprintf '%s\\n' \"$1\" >> prompt.txt\ngit branch --show-current > branch.txt\ngit add -A && git -c user.name=t -c user.email=t@t commit -qm work\nsleep 2\ncurl -s -o /dev/null -X POST -H \"X-Terminaly-Token: $TERMINALY_HOOK_TOKEN\" -d '{\"session_id\":\"conv-1\",\"last_assistant_message\":\"Report: done.\"}' \"http://127.0.0.1:$TERMINALY_HOOK_PORT/hook/$TERMINALY_SESSION_ID/Stop\"\nsleep 30\n",
        ]
        for (name, body) in scripts {
            let url = dir.appendingPathComponent(name)
            guard (try? body.write(to: url, atomically: true, encoding: .utf8)) != nil,
                  (try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)) != nil else { return nil }
        }
        return dir.path
    }

    private static func ideaChecks() -> Bool {
        var idea = Idea(id: UUID(uuidString: "1A2B3C4D-0000-4000-8000-000000000000")!, folder: "/tmp/p",
                        text: "  Añadir modo oscuro, ¡ya!\ncon un interruptor")
        let named = idea.title == "Añadir modo oscuro, ¡ya!" && idea.branchName == "idea/anadir-modo-oscuro-ya-1a2b"
        let bare = Idea(id: idea.id, folder: "/tmp/p", text: "¿?").branchName == "idea/1a2b"
        let brief = Idea.parsePolish("motd from the shell\n\(Idea.outputMark)\nGoal: x\nCheck: y\n")
        let asked = Idea.parsePolish("\(Idea.outputMark)\n**QUESTIONS**\n1. Which?\n")
        let nothing = Idea.parsePolish("noise\n\(Idea.outputMark)\n  \n")
        let parsed = brief.brief == "Goal: x\nCheck: y" && brief.questions == nil
            && asked.brief == nil && asked.questions == "1. Which?" && nothing.brief == nil && nothing.questions == nil
        idea.brief = "Goal: x"
        idea.branch = "idea/b"
        let prompt = idea.launchPrompt.hasPrefix("Goal: x\n") && idea.launchPrompt.contains("idea/b") && idea.launchPrompt.contains("Do not push")
        let invalid = Idea(folder: "relative", text: "x").problem != nil && Idea(folder: "/tmp", text: " \n").problem != nil
        // A page sends only the folder and the text.
        let lenient = (try? JSONDecoder().decode(Idea.self, from: Data(#"{"folder":"/tmp/p","text":"x"}"#.utf8)))?.state == .new
        // Going on with it: the questions one by one, the answers next to them, what the model is told.
        let questions = Idea.splitQuestions("1. Which format?\n   PDF or CSV\n\n2) All rows?\n- And a third")
        let split = questions == ["1. Which format?\nPDF or CSV", "2) All rows?", "- And a third"]
            && Idea.splitQuestions("Which one do you mean?") == ["Which one do you mean?"]
            && Idea.answers(to: questions, ["PDF", " ", "no"]) == "1. Which format?\nPDF or CSV\n→ PDF\n\n- And a third\n→ no"
            && Idea.answers(to: questions, ["", ""]) == nil
        idea.note(.model, "1. Which?")
        idea.note(.agent, "Report")
        let refine = idea.refinePrompt("smaller")
        let refined = refine.contains("The brief so far:\nGoal: x") && refine.contains("You: 1. Which?") && !refine.contains("Report")
            && refine.contains("Its author now says:\nsmaller") && idea.followPrompt("more").hasPrefix("more\n") && idea.followPrompt("more").contains("Goal: x")
        for i in 0..<60 { idea.note(.me, "note \(i)") }
        idea.note(.me, "  ")
        let capped = idea.thread?.count == Idea.maxNotes && idea.thread?.last?.text == "note 59"
        let stat = Idea.parseShortstat(" 3 files changed, 40 insertions(+), 2 deletions(-)")
        let one = Idea.parseShortstat(" 1 file changed, 1 insertion(+)")
        let counted = stat == (3, 40, 2) && one == (1, 1, 0) && Idea.parseShortstat("") == (0, 0, 0)
        print("0 ideas: named=\(named) bare=\(bare) parsed=\(parsed) prompt=\(prompt) invalid=\(invalid) lenient=\(lenient) split=\(split) refined=\(refined) capped=\(capped) counted=\(counted)")
        return named && bare && parsed && prompt && invalid && lenient && split && refined && capped && counted
    }

    private static func ideaRunChecks(_ store: AppStore) async -> Bool {
        let repoDir = TerminalyPaths.stateDir.appendingPathComponent("selftest-idea")
        try? FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        // As git names it (/private/var, not /var): the project is matched by its path.
        let repo = URL(fileURLWithPath: realpath(repoDir.path, nil).map { String(cString: $0) } ?? repoDir.path)
        for args in [["init", "-q"], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init"]] {
            _ = try? Git.runSync(args, in: repo.path)
        }
        let project = store.addProject(at: repo)
        store.addIdea("Selftest idea", to: project)
        store.addIdea("something vague", to: project)
        let added = await waitUntil(3) { store.ideas(in: project).count == 2 }
        guard added, let idea = store.ideas(in: project).first(where: { $0.text == "Selftest idea" }),
              let vague = store.ideas(in: project).first(where: { $0.text != "Selftest idea" }) else {
            print("9f ideas: add failed (\(store.ideaError ?? "no reply"))")
            return false
        }
        func now(_ id: UUID) -> Idea? { store.ideas.first { $0.id == id } }
        store.polishIdea(idea.id)
        store.polishIdea(vague.id)
        let polished = await waitUntil(10) { now(idea.id)?.state == .ready && now(vague.id)?.questions != nil }
            && now(idea.id)?.brief == "Goal: built.\nCheck: true" && now(vague.id)?.state == .new && now(vague.id)?.brief == nil
        // Editing the text drops the questions about it; writing a brief by hand makes it ready.
        var answered = now(vague.id) ?? vague
        answered.text = "something vague: the first one"
        answered.brief = "By hand"
        store.editIdea(answered)
        let edited = await waitUntil(3) { now(vague.id)?.state == .ready && now(vague.id)?.questions == nil }

        // The model's questions answered from the idea: it goes on with its conversation and writes the brief.
        store.addIdea("another vague one", to: project)
        _ = await waitUntil(3) { store.ideas(in: project).count == 3 }
        guard let asked = store.ideas(in: project).first(where: { $0.text == "another vague one" }) else { return false }
        store.polishIdea(asked.id)
        _ = await waitUntil(10) { now(asked.id)?.questions != nil }
        let listed = Idea.splitQuestions(now(asked.id)?.questions ?? "").count == 2 && now(asked.id)?.thread?.last?.who == .model
        store.sayToIdea(asked.id, "1. Which one?\n→ the first")
        let flags = TerminalyPaths.stateDir.appendingPathComponent("fake-idea/polish.args")
        let answeredIt = await waitUntil(10) { now(asked.id)?.state == .ready && now(asked.id)?.brief == "Goal: built as told.\nCheck: true" }
            && now(asked.id)?.questions == nil && now(asked.id)?.thread?.map(\.who) == [.model, .me]
            && (try? String(contentsOf: flags, encoding: .utf8))?.contains("--resume") == true
        // And a brief changed by saying what to change.
        store.sayToIdea(idea.id, "make it smaller")
        let refined = await waitUntil(10) { now(idea.id)?.brief == "Goal: built as told.\nCheck: true" }

        store.launchIdea(idea.id)
        let launched = await waitUntil(10) { now(idea.id)?.state == .launched && store.session(idea.id) != nil }
        let session = store.session(idea.id)
        let branch = now(idea.id)?.branch
        let worktree = session?.worktreePath ?? ""
        let adopted = session?.projectID == project.id && session?.title == "Selftest idea"
            && branch?.hasPrefix("idea/selftest-idea-") == true && session?.branch == branch
        // The file is there, empty, a moment before git writes the branch into it.
        let briefed = await waitUntil(5) {
            (try? String(contentsOfFile: worktree + "/branch.txt", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == branch
        } && (try? String(contentsOfFile: worktree + "/prompt.txt", encoding: .utf8))?.hasPrefix("Goal: built as told.") == true
        let stage = store.stage(of: now(idea.id) ?? idea) == .running
        // Not twice while its session runs.
        store.launchIdea(idea.id)
        let refused = await waitUntil(3) { store.ideaError?.contains("still running") == true }
        // Its turn ends: the session stops, the report is in the thread and its branch is counted.
        let reported = await waitUntil(12) { store.stage(of: now(idea.id) ?? idea) == .review && now(idea.id)?.changes?.commits == 1 }
            && now(idea.id)?.thread?.last == now(idea.id)?.thread?.last(where: { $0.who == .agent })
            && now(idea.id)?.thread?.last?.text == "Report: done." && now(idea.id)?.changes?.uncommitted == false
        // Said more: the stopped session starts again on it, in the same worktree.
        store.sayToIdea(idea.id, "also the empty case")
        let resumed = await waitUntil(8) { store.session(idea.id)?.status != .exited && now(idea.id)?.thread?.last?.who == .me }
        let followed = await waitUntil(12) { store.stage(of: now(idea.id) ?? idea) == .review && now(idea.id)?.changes?.commits == 2 }
            && (try? String(contentsOfFile: worktree + "/prompt.txt", encoding: .utf8))?.contains("also the empty case") == true
            && now(idea.id)?.thread?.filter { $0.who == .agent }.count == 2
        // Merged: into the project's branch, and its worktree, its branch and its session are gone.
        store.mergeIdea(idea.id)
        let target = (try? Git.runSync(["branch", "--show-current"], in: repo.path))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let merged = await waitUntil(10) { now(idea.id)?.state == .done && store.session(idea.id) == nil }
            && now(idea.id)?.merged == target && now(idea.id)?.branch == nil
            && FileManager.default.fileExists(atPath: repo.path + "/prompt.txt") && !FileManager.default.fileExists(atPath: worktree)
            && (try? Git.runSync(["branch", "--list", branch ?? "?"], in: repo.path))?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true

        // An agent that asks at its terminal before it is up says nothing by its hooks: the idea asks for
        // its author. Discarded while it waits: its work is gone and the idea is back where it was.
        store.addIdea("trust me", to: project)
        _ = await waitUntil(3) { store.ideas(in: project).contains { $0.text == "trust me" } }
        guard let quiet = store.ideas(in: project).first(where: { $0.text == "trust me" }) else { return false }
        store.launchIdea(quiet.id)
        let waiting = await waitUntil(12) { store.stage(of: now(quiet.id) ?? quiet) == .needsInput }
        let quietTree = store.session(quiet.id)?.worktreePath ?? ""
        let quietBranch = now(quiet.id)?.branch ?? "?"
        store.mergeIdea(quiet.id)
        let kept = await waitUntil(3) { store.ideaError?.contains("still at it") == true }
        store.discardIdea(quiet.id)
        let discarded = await waitUntil(12) { now(quiet.id)?.state == .new && store.session(quiet.id) == nil }
            && now(quiet.id)?.branch == nil && !quietTree.isEmpty && !FileManager.default.fileExists(atPath: quietTree)
            && (try? Git.runSync(["branch", "--list", quietBranch], in: repo.path))?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true

        var finished = now(vague.id) ?? vague
        finished.state = .done
        store.editIdea(finished)
        let done = await waitUntil(3) { now(vague.id)?.state == .done }
        for each in store.ideas(in: project) { store.removeIdea(each.id) }
        let removed = await waitUntil(3) { store.ideas(in: project).isEmpty }
        store.removeProject(project)
        print("9f ideas: polished=\(polished) edited=\(edited) asked=\(listed) answered=\(answeredIt) refined=\(refined) launched=\(launched) adopted=\(adopted) briefed=\(briefed) running=\(stage) refused=\(refused) reported=\(reported) resumed=\(resumed) followed=\(followed) merged=\(merged) waiting=\(waiting) kept=\(kept) discarded=\(discarded) done=\(done) removed=\(removed)")
        return polished && edited && listed && answeredIt && refined && launched && adopted && briefed && stage && refused
            && reported && resumed && followed && merged && waiting && kept && discarded && done && removed
    }

    private static func homeShellChecks(_ store: AppStore) async -> Bool {
        let projects = store.projects, workspace = store.selectedWorkspaceID, selected = store.selectedSessionID
        store.newHomeShell()
        guard let mine = store.session(store.selectedSessionID) else { return false }
        let started = mine.projectID == Project.home.id && store.workingDirectory(for: mine) == NSHomeDirectory()
            && store.selectedWorkspaceID == workspace && store.layout.sessionIDs.contains { $0 == mine.id }
        let running = await waitUntil(5) { store.terminals.isRunning(mine.id) && store.session(mine.id)?.status != .starting }
        // What the page asks for: a shell in the home folder nobody else knows.
        let out = await tly(["new", "--no-parent", "--cwd", NSHomeDirectory()])
        let other = UUID(uuidString: out.out.trimmingCharacters(in: .whitespacesAndNewlines))
        let adopted = await waitUntil(5) { store.session(other)?.projectID == Project.home.id }
        let listed = store.sidebarSessions(in: .home).map(\.session.id) == [mine.id, other].compactMap { $0 }
        // Saved with a project old versions do not know, and read back.
        let data = try? JSONEncoder().encode(store.session(mine.id))
        let kept = data.flatMap { try? JSONDecoder().decode(Session.self, from: $0) }?.projectID == Project.home.id
        for id in [mine.id, other].compactMap({ $0 }) { store.deleteSession(id) }
        let clean = store.projects == projects && store.sessions(in: .home).isEmpty
        if let selected { store.show(selected) }
        print("9g home shell: started=\(started) running=\(running) adopted=\(adopted) listed=\(listed) kept=\(kept) clean=\(clean)")
        return started && running && adopted && listed && kept && clean
    }

    private static func webChangesChecks(_ store: AppStore, project: Project) async -> Bool {
        let doomed = Session(id: UUID(), projectID: project.id, title: "Doomed", command: "", symbol: "terminal", createdAt: Date())
        store.sessions.append(doomed)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tly-web-\(UUID().uuidString)").path
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let added = WebChanges.NewProject(path: folder, name: "From the web", workspaceID: store.workspaces.first?.id)
        WebChanges.update {
            $0.deleted = [doomed.id]
            // A folder that already is a project is not added twice.
            $0.projects = [added, WebChanges.NewProject(path: project.path)]
        }
        let before = store.projects.count
        let applied = await waitUntil(3) { store.session(doomed.id) == nil && store.project(added.id) != nil }
        let p = store.project(added.id)
        let placed = p?.name == "From the web" && p?.path == folder && p?.workspaceID == store.workspaces.first?.id
        let once = store.projects.count == before + 1
        let cleared = await waitUntil(2) { !FileManager.default.fileExists(atPath: WebChanges.url.path) }

        // A workspace created on the page, with a new project in it and another moved there. This window
        // stays where it was; an unknown color or symbol gets one of the app's.
        let selected = store.selectedWorkspaceID
        let space = WebChanges.NewWorkspace(name: "Web space", symbol: "leaf.fill", color: "green")
        let odd = WebChanges.NewWorkspace(name: "Odd", symbol: "nope", color: "nope")
        let inside = WebChanges.NewProject(path: folder + "/inside", workspaceID: space.id)
        WebChanges.update {
            $0.workspaces = [space, odd]
            $0.projects = [inside]
            $0.moves = [WebChanges.Move(projectID: added.id, workspaceID: space.id),
                        WebChanges.Move(projectID: added.id, workspaceID: UUID())]
        }
        let created = await waitUntil(3) { store.workspaces.contains { $0.id == space.id } && store.project(inside.id) != nil }
        let made = store.workspaces.first { $0.id == space.id }
        let styled = made?.name == "Web space" && made?.symbol == "leaf.fill" && made?.color == .green
            && store.workspaces.first { $0.id == odd.id }.map { Workspace.symbols.contains($0.symbol) } == true
        let moved = store.project(added.id)?.workspaceID == space.id && store.project(inside.id)?.workspaceID == space.id
        let stayed = store.selectedWorkspaceID == selected && store.renamingWorkspaceID == nil
        let emptied = await waitUntil(2) { !FileManager.default.fileExists(atPath: WebChanges.url.path) }
        for id in [added.id, inside.id] { if let p = store.project(id) { store.removeProject(p) } }
        for id in [space.id, odd.id] { store.deleteWorkspace(id) }
        print("9e web changes: applied=\(applied) placed=\(placed) once=\(once) cleared=\(cleared) workspace=\(created) styled=\(styled) moved=\(moved) stayed=\(stayed) emptied=\(emptied)")
        return applied && placed && once && cleared && created && styled && moved && stayed && emptied
    }

    private static func toolActivityChecks() -> Bool {
        let long = String(repeating: "x", count: 80)
        let cases: [(String?, [String: Any]?, String?)] = [
            ("Edit", ["file_path": "/repo/Sources/AppStore.swift", "old_string": "a"], "Edit AppStore.swift"),
            ("Bash", ["command": "npm test\nnpm run lint", "description": "Run tests"], "Bash: npm test"),
            ("Grep", ["pattern": "foo", "path": "/repo/Sources"], "Grep: foo"),
            ("WebFetch", ["url": "https://example.com", "prompt": "Summary"], "WebFetch: https://example.com"),
            ("Task", ["description": "Find callers", "prompt": "Long prompt"], "Task: Find callers"),
            ("mcp__github__create_issue", ["title": "Bug"], "create_issue"),
            ("Bash", ["command": long], "Bash: " + String(long.prefix(59)) + "…"),
            ("shell", ["command": ["bash", "-lc", "cargo build"]], "shell: cargo build"),
            ("TodoWrite", nil, "TodoWrite"),
            (nil, ["command": "ls"], nil),
        ]
        let checks = cases.map { ToolActivity.summary(toolName: $0.0, input: $0.1) == $0.2 }
        print("0 tool activity: \(checks.map { $0 ? "ok" : "FAIL" })")
        return !checks.contains(false)
    }

    private static func filterChecks() -> Bool {
        let pid = UUID()
        func s(_ title: String, _ status: SessionStatus, branch: String? = nil) -> Session {
            var s = Session(projectID: pid, title: title, command: "", symbol: "terminal")
            s.status = status
            s.branch = branch
            return s
        }
        let boss = s("Jefe", .idle), w1 = s("Worker Álgebra", .needsInput), w2 = s("Docs", .working, branch: "feat/búsqueda")
        let solo = s("Shell", .working)
        let groups = [(session: boss, workers: [w1, w2], collapsed: false), (session: solo, workers: [], collapsed: false)]
        func titles(_ f: SessionFilter, collapsed: Bool = false) -> [String] {
            var g = groups
            g[0].collapsed = collapsed
            return f.rows(g, projectName: "Proyecto Ñandú").map(\.session.title)
        }
        let checks = [
            titles(SessionFilter()) == ["Jefe", "Worker Álgebra", "Docs", "Shell"],
            titles(SessionFilter(query: "algebra")) == ["Jefe", "Worker Álgebra"],      // worker keeps its parent
            titles(SessionFilter(query: "JEFE")) == ["Jefe", "Worker Álgebra", "Docs"], // parent keeps its workers
            titles(SessionFilter(query: "busqueda")) == ["Jefe", "Docs"],               // branch, no accents
            titles(SessionFilter(query: "nandu sh")) == ["Shell"],                      // project name + title
            titles(SessionFilter(status: .needsInput), collapsed: true) == ["Jefe", "Worker Álgebra"],
            titles(SessionFilter(status: .working)) == ["Jefe", "Docs", "Shell"],
            titles(SessionFilter(query: "zzz")).isEmpty,
        ]
        print("0 sidebar filter: \(checks.map { $0 ? "ok" : "FAIL" })")
        return !checks.contains(false)
    }

    private static func broadcastChecks() -> Bool {
        let api = UUID(), web = UUID(), alg = UUID()
        let sessions = [(id: api, title: "API fix"), (id: web, title: "Web UI"), (id: alg, title: "Worker Álgebra")]
        func p(_ text: String) -> (String, Set<UUID>) {
            let r = BroadcastParser.parse(text: text, sessions: sessions)
            return (r.cleanText, r.matchedIDs)
        }
        let checks = [
            p("run the tests") == ("run the tests", []),
            p("@api run the tests") == ("run the tests", [api]),
            p("@WEB, @algebra: rebase on main") == ("rebase on main", [web, alg]),    // case, accents, punctuation
            p("@api-fix and @worker go") == ("and go", [api, alg]),                    // dashes for spaces, word prefix
            p("mail me@api.dev about @nobody") == ("mail me@api.dev about @nobody", []), // not a mention / no match kept
            p("fix it\n@ui") == ("fix it", [web]),
        ]
        print("0 broadcast: \(checks.map { $0 ? "ok" : "FAIL" })")
        return !checks.contains(false)
    }

    /// Pinned sessions first within their project, workers only among their siblings; the
    /// command each agent uses to clear its context.
    private static func pinAndClearChecks() -> Bool {
        let pid = UUID(), other = UUID()
        var t = Date(timeIntervalSinceReferenceDate: 0)
        func s(_ title: String, pinned: Bool = false, parent: Session? = nil, project: UUID? = nil) -> Session {
            t += 1
            var s = Session(projectID: project ?? pid, title: title, command: "", symbol: "terminal", createdAt: t)
            s.pinned = pinned
            s.parentID = parent?.id
            return s
        }
        let a = s("A"), b = s("B"), w1 = s("W1", parent: b), w2 = s("W2", pinned: true, parent: b)
        let c = s("C", pinned: true), wc = s("WC", parent: c), elsewhere = s("X", pinned: true, project: other)
        var collapsed = b
        collapsed.workersCollapsed = true
        func order(_ list: [Session]) -> [String] {
            SessionOrder.sidebar(list, project: pid).map { ($0.isWorker ? "-" : "") + $0.session.title }
        }
        let all = [a, b, w1, w2, c, wc, elsewhere]
        let checks = [
            order(all) == ["C", "-WC", "A", "B", "-W2", "-W1"],
            order([a, collapsed, w1, w2]) == ["A", "B"],
            // A pinned worker stays under its parent even when the parent is not pinned.
            order([a, b, w2]) == ["A", "B", "-W2"],
            AgentClear.command(for: "claude --model opus") == "/clear",
            AgentClear.command(for: "codex") == "/new",
            AgentClear.command(for: "opencode") == "/new",
            AgentClear.command(for: "") == nil && AgentClear.command(for: "npm run dev") == nil,
        ]
        print("0 pinned order / clear: \(checks.map { $0 ? "ok" : "FAIL" })")
        return !checks.contains(false)
    }

    /// The help has the same pages, in the same shape, in both languages, and its text parses.
    private static func helpChecks() -> Bool {
        let en = HelpContent.topics(spanish: false), es = HelpContent.topics(spanish: true)
        func shape(_ t: HelpTopic) -> [String] {
            [t.id, t.icon] + t.blocks.map { block -> String in
                switch block {
                case .heading: "h"
                case .text: "t"
                case .bullets(let items): "b\(items.count)"
                case .keys(let rows): "k\(rows.count)"
                case .code(let code): "c\(code.split(separator: "\n", omittingEmptySubsequences: false).count)"
                case .note: "n"
                }
            }
        }
        var ok = !en.isEmpty && en.map(shape) == es.map(shape) && Set(en.map(\.id)).count == en.count
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        for topic in en + es {
            for block in topic.blocks {
                if case .keys(let rows) = block, rows.contains(where: { $0.count != 2 }) { ok = false }
                if (try? AttributedString(markdown: block.plainText, options: options)) == nil { ok = false }
            }
        }
        ok = ok && HelpContent.search("mcp memoria", in: es).contains { $0.id == "mcp" }
            && HelpContent.search("SWARM worktree", in: en).contains { $0.id == "swarm" }
            && HelpContent.search("zzzz", in: en).isEmpty
            && HelpContent.search("  ", in: en).count == en.count
        print("0 help: \(ok ? "ok" : "FAIL")")
        return ok
    }

    /// MCP switches against a made-up Claude Code config: never the real `~/.claude.json`.
    private static func mcpChecks() -> Bool {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("tly-mcp-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? fm.removeItem(at: base) }
        let config = base.appendingPathComponent("config"), project = base.appendingPathComponent("project")
        let plugin = base.appendingPathComponent("plugin")
        for dir in [config.appendingPathComponent("plugins"), project, plugin] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        func write(_ object: [String: Any], _ url: URL) {
            try? JSONSerialization.data(withJSONObject: object).write(to: url)
        }
        let paths = ClaudeMCP.Paths(configDir: config)
        write(["userID": "keep", "mcpServers": ["alpha": ["command": "true"], "beta": ["command": "true"]],
               "projects": [project.path: ["mcpServers": ["gamma": ["command": "true"]], "disabledMcpServers": ["beta"]]]],
              paths.stateFile)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.stateFile.path)
        write(["mcpServers": ["delta": ["command": "true"]]], project.appendingPathComponent(".mcp.json"))
        write(["enabledPlugins": ["tool@market": true, "off@market": false]], config.appendingPathComponent("settings.json"))
        write(["plugins": ["tool@market": [["installPath": plugin.path]], "off@market": [["installPath": plugin.path]]]],
              config.appendingPathComponent("plugins/installed_plugins.json"))
        write(["mcpServers": ["probe": ["command": "true"]]], plugin.appendingPathComponent(".mcp.json"))

        func state() -> [String] {
            ClaudeMCP.servers(for: project.path, paths: paths).map { "\($0.name)=\($0.enabled ? 1 : 0)" }
        }
        var checks = [state() == ["alpha=1", "beta=0", "delta=1", "gamma=1", "plugin:tool:probe=1"]]
        try? ClaudeMCP.setEnabled("plugin:tool:probe", false, for: project.path, paths: paths)
        try? ClaudeMCP.setEnabled("beta", true, for: project.path, paths: paths)
        checks.append(state() == ["alpha=1", "beta=1", "delta=1", "gamma=1", "plugin:tool:probe=0"])
        // The rest of the file and its mode survive, and the lock is released.
        let saved = (try? JSONSerialization.jsonObject(with: Data(contentsOf: paths.stateFile))) as? [String: Any]
        let mode = (try? fm.attributesOfItem(atPath: paths.stateFile.path))?[.posixPermissions] as? Int
        checks.append(saved?["userID"] as? String == "keep" && mode == 0o600 && !fm.fileExists(atPath: paths.stateFile.path + ".lock"))
        // A lock someone else holds is respected.
        try? fm.createDirectory(atPath: paths.stateFile.path + ".lock", withIntermediateDirectories: false)
        var refused = false
        do { try ClaudeMCP.setEnabled("alpha", false, for: project.path, paths: paths) } catch { refused = true }
        checks.append(refused && state().first == "alpha=1")
        try? fm.removeItem(atPath: paths.stateFile.path + ".lock")
        // Off by default: switched off once per project, then the project's own choice stands.
        let defaults = base.appendingPathComponent("mcp-defaults.json")
        try? ClaudeMCP.setOffByDefault("alpha", true, defaults: defaults)
        let listed = ClaudeMCP.globalServers(paths: paths, defaults: defaults).map { "\($0.name)=\($0.enabled ? 1 : 0)" }
        checks.append(listed == ["alpha=0", "beta=1", "plugin:tool:probe=1"])
        ClaudeMCP.applyDefaults(for: project.path, paths: paths, defaults: defaults)
        checks.append(state().first == "alpha=0")
        try? ClaudeMCP.setEnabled("alpha", true, for: project.path, paths: paths)
        ClaudeMCP.applyDefaults(for: project.path, paths: paths, defaults: defaults)
        checks.append(state().first == "alpha=1")
        print("0 mcp servers: \(checks.map { $0 ? "ok" : "FAIL" })")
        return !checks.contains(false)
    }

    /// "Show Changes": git output parsing with literal samples, then a throwaway repo with a branch.
    private static func changesChecks() -> Bool {
        let status = GitChanges.parseStatus(" M Sources/a.swift\0A  new.txt\0R  b2.swift\0b.swift\0?? notes/todo.md\0 D gone.txt\0UU clash.swift\0")
        let numstat = GitChanges.parseNumstat("3\t1\tSources/a.swift\0-\t-\tlogo.png\05\t0\t\0b.swift\0b2.swift\0")
        var checks = [
            status.map { "\($0.status) \($0.path)\($0.oldPath.map { " <" + $0 } ?? "")" }
                == ["M Sources/a.swift", "A new.txt", "R b2.swift <b.swift", "? notes/todo.md", "D gone.txt", "U clash.swift"],
            numstat["Sources/a.swift"]?.added == 3 && numstat["Sources/a.swift"]?.removed == 1,
            numstat["logo.png"].map { $0.added == nil && $0.removed == nil } == true,
            numstat["b2.swift"]?.added == 5 && numstat.count == 3,
            GitChanges.parseLog("abc1234 Add thing\ndef5678 Fix: other one\n").map { "\($0.sha)|\($0.subject)" }
                == ["abc1234|Add thing", "def5678|Fix: other one"],
            GitChanges.parseShortstat(" 3 files changed, 10 insertions(+), 2 deletions(-)\n") == .init(files: 3, insertions: 10, deletions: 2),
            GitChanges.parseShortstat(" 1 file changed, 1 deletion(-)") == .init(files: 1, insertions: 0, deletions: 1),
            GitChanges.parseShortstat("") == nil,
        ]
        let fm = FileManager.default
        let repo = fm.temporaryDirectory.appendingPathComponent("tly-changes-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer {
            try? fm.removeItem(at: repo)
            try? fm.removeItem(atPath: Git.worktreePath(repo: repo.path, branch: "work"))
            try? fm.removeItem(atPath: repo.path + ".worktrees")
        }
        do {
            try fm.createDirectory(at: repo, withIntermediateDirectories: true)
            let id = ["-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false"]
            try Git.runSync(["init", "-q", "-b", "main"], in: repo.path)
            try "a\nb\n".write(to: repo.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
            try Git.runSync(["add", "."], in: repo.path)
            try Git.runSync(id + ["commit", "-q", "-m", "init"], in: repo.path)
            let wt = try Git.addWorktreeSync(repo: repo.path, branch: "work")
            try "x\n".write(to: URL(fileURLWithPath: wt).appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
            try Git.runSync(["add", "."], in: wt)
            try Git.runSync(id + ["commit", "-q", "-m", "Add b"], in: wt)
            try "a\nc\nd\n".write(to: URL(fileURLWithPath: wt).appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
            try "1\n2\n3".write(to: URL(fileURLWithPath: wt).appendingPathComponent("new.txt"), atomically: true, encoding: .utf8)
            let c = try GitChanges.load(directory: wt, branch: "work", isWorktree: true)
            checks.append(c.files.map { "\($0.status) \($0.path) +\($0.added ?? -1) -\($0.removed ?? -1)" }
                == ["M a.txt +2 -1", "? new.txt +3 -0"])
            checks.append(c.base == "main" && c.commits.map(\.subject) == ["Add b"]
                && c.branchStat == .init(files: 1, insertions: 1, deletions: 0))
            checks.append(try GitChanges.load(directory: repo.path, branch: nil, isWorktree: false).isEmpty)
        } catch {
            print("0 show changes: \(error.localizedDescription)")
            checks.append(false)
        }
        print("0 show changes: \(checks.map { $0 ? "ok" : "FAIL" })")
        return !checks.contains(false)
    }

    /// Terminal views actually in the window, topmost per container (what the user sees).
    private static func visibleTerminals() -> [AgentTerminalView] {
        guard let root = NSApp.windows.first(where: { $0.isVisible })?.contentView else { return [] }
        var result: [AgentTerminalView] = []
        func walk(_ v: NSView) {
            let terms = v.subviews.compactMap { $0 as? AgentTerminalView }
            if let top = terms.last, !top.isHiddenOrHasHiddenAncestor { result.append(top) }
            if terms.count > 1 { result.append(contentsOf: terms.dropLast()) }  // stacked = bug
            v.subviews.filter { !($0 is AgentTerminalView) }.forEach(walk)
        }
        walk(root)
        return result
    }

    private static func finish(_ ok: Bool, _ msg: String) {
        print(ok ? "SELFTEST PASS" : "SELFTEST FAIL \(msg)")
        AppStore.shared.terminals.stopAll()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(ok ? 0 : 1) }
    }
}
