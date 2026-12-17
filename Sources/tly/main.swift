import Darwin
import Foundation
import TerminalyKit

let usage = """
tly — Terminaly session host

  tly daemon                         run the session host (started automatically)
  tly web                            serve the browser UI on the local network (enable it in Terminaly settings)
  tly ls [--json]                    list sessions
  tly new [--cwd DIR] [--command CMD] [--json]
          [--title NAME]             name shown in Terminaly
          [--prompt TEXT]            first prompt, passed to CMD as its argument
          [--worktree BRANCH]        run in a git worktree of the repository in DIR, on BRANCH
          [--no-parent]              don't make it a worker of the session this runs in
          [--sandbox] [--agent claude|codex] [--name NAME] [--memory SIZE] [--cpus N]
                                     run the agent in a Docker sandbox (sbx) whose workspace is DIR;
                                     the sandbox is named after the folder unless --name is given
  tly send <id> <text...> [--enter]  type text into a session
  tly ask <id> <text...> [--timeout S] [--json]
                                     send a prompt, wait for the turn to finish and print the answer
  tly result <id> [--json]           the answer of the last finished turn
  tly logs <id> [--lines N]          recent output (raw)
  tly attach <id>                    attach this terminal (detach: Ctrl-\\)
  tly wait <id>... [--any] [--timeout S] [--json]
                                     block until the sessions (or any of them) are idle or need input
  tly pause <id>                     stop a session's processes (SIGSTOP) until resumed
  tly resume <id>                    continue a paused session
  tly kill <id> [--tree]             hang up a session (and its workers)
  tly rm <id> [--tree]               kill and forget a session (and its workers)
  tly shutdown                       stop the host and all sessions
  tly cron [ls] [--all] [--json]     scheduled tasks of the project in this folder (or of every project)
  tly cron add --title NAME --purpose WHY (--schedule "M H D M W" | --at WHEN | --in 30m)
          [--command CMD] [--prompt TEXT] [--cwd DIR] [--keep-open] [--disabled] [--json]
                                     run CMD (default: claude) in the project at that time, with the prompt;
                                     the session stops when the run is done unless --keep-open;
                                     --schedule is a cron expression in local time, --at "2026-12-07 09:00" or "09:00"
  tly cron enable|disable|run|rm <id>
                                     turn a task on or off, run it now, delete it
  tly idea [ls] [--all] [--json]     ideas of the project in this folder (or of every project)
  tly idea add <text...> [--cwd DIR] [--json]
                                     write an idea down
  tly idea polish|launch|done|rm <id>
                                     have a model turn it into a brief; start an agent on it, in its own
                                     worktree and branch, that commits there and stops; mark it done; delete it
  tly idea show <id>                 its brief, what was said about it and what its branch holds
  tly idea say <id> <text...>        go on with it: to the model before it is launched, to its agent after
  tly idea merge|discard <id>        merge its branch into the project's and clean up, or throw its work away
  tly sandbox [ls | stop <name> | rm <name>]
                                     Docker sandboxes (sbx) and the session that shows each one
  tly sandbox bridge [status | install | remove]
                                     register tly in sbx so sandboxes report the agent's status
  tly sbx-bridge [name] | sbx-load <name>
                                     the MCP server sbx runs for that, and its loader (not for people)

<id> may be any unique prefix of the session UUID.
A session started from inside another one (TERMINALY_SESSION_ID) becomes its worker.
Exit status of ask: 0 answered, 2 the session needs input, 3 timeout, 1 anything else.
"""

func fail(_ s: String) -> Never {
    FileHandle.standardError.write(Data("tly: \(s)\n".utf8))
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())

func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}

func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}

var selfPath: String {
    var size: UInt32 = 4096
    var buf = [CChar](repeating: 0, count: Int(size))
    _ = _NSGetExecutablePath(&buf, &size)
    return URL(fileURLWithPath: String(cString: buf)).resolvingSymlinksInPath().path
}

func connection() -> SyncConnection {
    do {
        return SyncConnection(fd: try DaemonLauncher.connect(tlyPath: selfPath))
    } catch {
        fail("cannot reach daemon: \(error)")
    }
}

func call(_ conn: SyncConnection, _ msg: Message) -> Message {
    do {
        let r = try conn.request(msg)
        if let e = r.error { fail(e) }
        return r
    } catch {
        fail("\(error)")
    }
}

func resolve(_ conn: SyncConnection, _ prefix: String?) -> SessionInfo {
    guard let prefix = prefix?.lowercased() else { fail("missing session id") }
    let all = call(conn, Message(type: "list")).sessions ?? []
    let matches = all.filter { $0.id.uuidString.lowercased().hasPrefix(prefix) }
    guard matches.count == 1 else { fail(matches.isEmpty ? "no session \(prefix)" : "ambiguous id \(prefix)") }
    return matches[0]
}

func short(_ id: UUID) -> String { String(id.uuidString.prefix(8)).lowercased() }

let finished: Set<String> = ["idle", "needsInput", "exited"]

/// Prints the answer of the last turn; a session that has none (no hooks, no output) prints nothing.
func printResult(_ conn: SyncConnection, _ s: SessionInfo, json: Bool) {
    let r = call(conn, Message(type: "result", id: s.id))
    if json {
        struct Out: Encodable { let id: UUID; let status: String?; let turns: Int?; let result: String? }
        printJSON(Out(id: s.id, status: r.status, turns: r.turns, result: r.text))
    } else if let text = r.text {
        print(text)
    }
}

func printJSON(_ value: some Encodable) {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    enc.dateEncodingStrategy = .iso8601
    print(String(decoding: try! enc.encode(value), as: UTF8.self))
}

guard let cmd = args.first else {
    print(usage)
    exit(0)
}
args.removeFirst()

switch cmd {
case "daemon":
    Daemon().run()

case "web":
    guard let config = WebConfig.load(), config.enabled else { fail("web access is off; turn it on in Terminaly → Settings → Web") }
    guard let root = WebServer.findWebRoot() else { fail("web files not found (Resources/web)") }
    WebServer(config: config, webRoot: root).run()

case "ls":
    let json = flag("--json")
    let conn = connection()
    let all = call(conn, Message(type: "list")).sessions ?? []
    if json { printJSON(all) ; break }
    if all.isEmpty { print("no sessions") }
    // Workers right under the session that started them.
    let known = Set(all.map(\.id))
    let roots = all.filter { $0.parent == nil || !known.contains($0.parent!) }
    let list = roots.flatMap { root in [root] + all.filter { $0.parent == root.id } }
    for s in list {
        let cmd = s.command.isEmpty ? "(shell)" : s.command
        let cwd = (s.cwd as NSString).abbreviatingWithTildeInPath
        let name = s.title.map { "  [\($0)]" } ?? ""
        let indent = s.parent == nil ? "" : "  └ "
        print("\(indent)\(short(s.id))  \(s.status.padding(toLength: 10, withPad: " ", startingAt: 0))  \(cmd)  \(cwd)\(name)")
    }

case "new":
    let cwd = option("--cwd") ?? FileManager.default.currentDirectoryPath
    let command = option("--command") ?? ""
    let sandboxed = flag("--sandbox")
    let agent = option("--agent"), sandboxName = option("--name"), memory = option("--memory"), cpus = option("--cpus")
    let json = flag("--json")
    let prompt = option("--prompt")
    let worktree = option("--worktree")
    let noParent = flag("--no-parent")
    var m = Message(type: "create")
    m.cwd = (cwd as NSString).expandingTildeInPath
    m.command = command
    m.title = option("--title")
    m.prompt = prompt
    if !noParent { m.parent = ProcessInfo.processInfo.environment["TERMINALY_SESSION_ID"].flatMap(UUID.init(uuidString:)) }
    if sandboxed {
        guard Sandbox.available else { fail("--sandbox needs sbx (Docker Sandboxes) on this machine") }
        guard command.isEmpty else { fail("--sandbox runs an agent: use --agent, not --command") }
        // Whether sbx hands extra arguments to the agent is not settled yet.
        guard prompt == nil else { fail("--prompt is not supported with --sandbox yet") }
        guard Sandbox.agents.contains(agent ?? "claude") else { fail("--agent must be one of: \(Sandbox.agents.joined(separator: ", "))") }
        if let sandboxName, !Sandbox.isValidName(sandboxName) {
            fail("invalid sandbox name \(sandboxName): lowercase letters, digits and hyphens, not an agent's name")
        }
    } else if agent != nil || sandboxName != nil || memory != nil || cpus != nil {
        fail("--agent, --name, --memory and --cpus go with --sandbox")
    }
    if let prompt, command.isEmpty || prompt.isEmpty { fail("--prompt needs --command and some text") }
    if let worktree {
        let branch = Git.sanitizeBranch(worktree)
        guard !branch.isEmpty else { fail("invalid branch name \(worktree)") }
        do {
            let repo = try Git.mainRepository(of: m.cwd!)
            // From the commit of the folder it is launched in: a lead in its own worktree hands its work on.
            let head = try? Git.runSync(["rev-parse", "--verify", "HEAD"], in: m.cwd!)
            m.cwd = try Git.addWorktreeSync(repo: repo, branch: branch, base: head)
            m.projectPath = repo
            m.branch = branch
        } catch {
            fail("worktree: \(error.localizedDescription)")
        }
    }
    if sandboxed {
        // The host keeps the sandbox's name and lists it: that is how the app adopting the session
        // (no state.json here) and `tly sbx-bridge` learn which sandbox it shows.
        let id = UUID()
        let name = sandboxName ?? Sandbox.defaultName(folder: m.projectPath ?? m.cwd!, session: id)
        guard Sandbox.isValidName(name) else { fail("invalid sandbox name \(name)") }
        m.id = id
        m.sandbox = name
        m.command = Sandbox.createCommand(name: name, agent: agent ?? "claude", memory: memory, cpus: cpus,
                                          bridgeTly: Sandbox.bridgeLoader(tlyPath: selfPath))
    }
    let conn = connection()
    m.cols = 120
    m.rows = 32
    let r = call(conn, m)
    if json, let s = r.sessions?.first { printJSON(s) } else { print(r.id!.uuidString.lowercased()) }

case "send":
    let enter = flag("--enter")
    let conn = connection()
    let s = resolve(conn, args.first)
    var m = Message(type: "send", id: s.id)
    m.text = args.dropFirst().joined(separator: " ")
        .replacingOccurrences(of: "\\r", with: "\r")
        .replacingOccurrences(of: "\\n", with: "\n")
        .replacingOccurrences(of: "\\t", with: "\t")
        .replacingOccurrences(of: "\\e", with: "\u{1b}")
    m.enter = enter
    _ = call(conn, m)

case "ask":
    let timeout = Double(option("--timeout") ?? "") ?? 0
    let json = flag("--json")
    let conn = connection()
    let s = resolve(conn, args.first)
    let text = args.dropFirst().joined(separator: " ")
    guard !text.isEmpty else { fail("nothing to ask") }
    guard s.running else { fail("session \(short(s.id)) has exited") }
    // Its current turn would end first and be taken for the answer.
    guard s.status != "working" else { fail("session \(short(s.id)) is busy: `tly wait` for it first") }
    guard s.status != "paused" else { fail("session \(short(s.id)) is paused") }
    // Text plus Enter would answer its permission dialog (Enter accepts it). Only then: an agent that
    // finished and reminds the person it is waiting also reports needsInput, and that one can be asked.
    if s.permission == true {
        FileHandle.standardError.write(Data("tly: session \(short(s.id)) needs input: permission\n".utf8))
        exit(2)
    }
    var m = Message(type: "send", id: s.id)
    m.text = text
    m.enter = true
    guard let sentAt = call(conn, m).turns else { fail("the running daemon is too old for `ask`; it updates once no session is running") }
    conn.discardEvents()
    let deadline = timeout > 0 ? Date().addingTimeInterval(timeout) : .distantFuture
    while true {
        guard let frame = (try? conn.nextFrame(before: deadline)) ?? nil else {
            if Date() >= deadline { FileHandle.standardError.write(Data("tly: timeout\n".utf8)); exit(3) }
            fail("daemon closed connection")
        }
        guard let e = frame.message, e.id == s.id else { continue }
        if e.type == "removed" { fail("session removed") }
        guard e.type == "status" else { continue }
        if (e.turns ?? 0) > sentAt {
            printResult(conn, s, json: json)
            exit(0)
        }
        if e.status == "needsInput" {
            FileHandle.standardError.write(Data("tly: session \(short(s.id)) needs input: \(e.detail ?? "waiting")\n".utf8))
            exit(2)
        }
        if e.status == "exited" { fail("session \(short(s.id)) exited") }
    }

case "result":
    let json = flag("--json")
    let conn = connection()
    printResult(conn, resolve(conn, args.first), json: json)

case "logs":
    let lines = Int(option("--lines") ?? "") ?? 200
    let conn = connection()
    let s = resolve(conn, args.first)
    var m = Message(type: "logs", id: s.id)
    m.lines = lines
    print(call(conn, m).text ?? "")

case "kill", "rm":
    let tree = flag("--tree")
    let conn = connection()
    let s = resolve(conn, args.first)
    var targets = [s.id]
    if tree {
        // Workers first: nothing is left reporting to a parent that is gone.
        let workers = (call(conn, Message(type: "list")).sessions ?? []).filter { $0.parent == s.id }.map(\.id)
        targets = workers + targets
    }
    for id in targets { _ = call(conn, Message(type: cmd == "kill" ? "kill" : "remove", id: id)) }

case "pause", "resume":
    let conn = connection()
    let s = resolve(conn, args.first)
    _ = call(conn, Message(type: cmd == "pause" ? "pause" : "continue", id: s.id))

case "wait":
    let timeout = Double(option("--timeout") ?? "") ?? 0
    let any = flag("--any")
    let json = flag("--json")
    let conn = connection()
    guard !args.isEmpty else { fail("missing session id") }
    let targets = args.map { resolve(conn, $0).id }
    var state: [UUID: SessionInfo] = [:]
    for s in call(conn, Message(type: "list")).sessions ?? [] where targets.contains(s.id) { state[s.id] = s }
    conn.discardEvents()
    let deadline = timeout > 0 ? Date().addingTimeInterval(timeout) : .distantFuture
    func done() -> [SessionInfo] { targets.compactMap { state[$0] }.filter { finished.contains($0.status) } }
    while any ? done().isEmpty : done().count < targets.count {
        guard let frame = (try? conn.nextFrame(before: deadline)) ?? nil else {
            fail(Date() >= deadline ? "timeout" : "daemon closed connection")
        }
        guard let e = frame.message, let id = e.id, state[id] != nil else { continue }
        if e.type == "removed" { fail("session removed") }
        guard e.type == "status", let status = e.status else { continue }
        state[id]!.status = status
        state[id]!.turns = e.turns ?? state[id]!.turns
        state[id]!.permission = e.permission
    }
    let out = done()
    if json {
        printJSON(out)
    } else if targets.count == 1 {
        print(out[0].status)
    } else {
        for s in out { print("\(short(s.id))  \(s.status)") }
    }
    exit(0)

case "attach":
    let conn = connection()
    let s = resolve(conn, args.first)
    AttachSession(conn: conn, session: s.id).run()

case "sandbox":
    sandboxCommand(args)

case "cron":
    cronCommand()

case "idea":
    ideaCommand()

case "sbx-bridge":
    SandboxBridge.run(sandbox: args.first)

case "sbx-load":
    // Run in the background by a sandbox session: the sandbox takes a while to be up.
    guard let name = args.first, Sandbox.isValidName(name) else { fail("usage: tly sbx-load <sandbox>") }
    for attempt in 1...30 {
        sleep(3)
        do {
            try Sandbox.loadBridge(into: name)
            SandboxBridge.log("loaded into \(name) (attempt \(attempt))")
            exit(0)
        } catch {
            if attempt == 30 { SandboxBridge.log("could not load into \(name): \(error.localizedDescription)") }
        }
    }
    exit(1)

case "shutdown":
    guard let fd = try? UnixSocket.connect(TerminalyPaths.socket) else {
        print("not running")
        break
    }
    _ = call(SyncConnection(fd: fd), Message(type: "shutdown"))

case "-h", "--help", "help":
    print(usage)

default:
    fail("unknown command \(cmd)\n\n\(usage)")
}

/// `tly sandbox ...`. Runs sbx, so it blocks: fine in the CLI.
func sandboxCommand(_ args: [String]) {
    guard Sandbox.available else { fail("sandboxes need sbx (Docker Sandboxes) on this machine") }
    do {
        switch args.first ?? "ls" {
        case "ls":
            let all = try Sandbox.list()
            // The sessions that show them, from a host that is already running: never start one for this.
            var shownBy: [String: UUID] = [:]
            if let fd = try? UnixSocket.connect(TerminalyPaths.socket) {
                let live = (try? SyncConnection(fd: fd).request(Message(type: "list")))?.sessions ?? []
                for s in live where s.running { if let box = s.sandbox { shownBy[box] = s.id } }
            }
            if all.isEmpty { print("no sandboxes") }
            for box in all {
                let session = shownBy[box.name].map { "  session \(short($0))" } ?? ""
                print("\(box.name.padding(toLength: 28, withPad: " ", startingAt: 0))  \((box.status ?? "?").padding(toLength: 8, withPad: " ", startingAt: 0))  \((box.agent ?? "").padding(toLength: 7, withPad: " ", startingAt: 0))\(session)")
            }
        case "stop", "rm":
            guard args.count > 1 else { fail("usage: tly sandbox \(args[0]) <name>") }
            guard try Sandbox.list().contains(where: { $0.name == args[1] }) else { fail("no sandbox \(args[1])") }
            if args[0] == "stop" { try Sandbox.stop(args[1]) } else { try Sandbox.remove(args[1]) }
        case "bridge":
            var config = DaemonConfig.load()
            switch args.dropFirst().first ?? "status" {
            case "install":
                if !(try Sandbox.bridgeRegistered()) { try Sandbox.addBridge(executable: selfPath) }
                print("Sandbox sessions started from now on report the agent's status.")
                print("One already running: sbx mcp load \(Sandbox.bridgeName) --sandbox <name>")
            case "remove":
                try Sandbox.removeBridge()
            case "status":
                break
            default:
                fail("usage: tly sandbox bridge [status | install | remove]")
            }
            // What sbx says, not a note of ours: it may have been registered or removed by hand.
            let registered = try Sandbox.bridgeRegistered()
            if (config.sandboxBridge == true) != registered {
                config.sandboxBridge = registered ? true : nil
                try config.save()
            }
            print("bridge: \(registered ? "installed" : "not installed")  log: \(SandboxBridge.logURL.path)")
        default:
            fail("usage: tly sandbox [ls | stop <name> | rm <name> | bridge [status | install | remove]]")
        }
    } catch {
        fail("sbx: \(error.localizedDescription)")
    }
}

/// The project a folder belongs to: its repository (also from a worktree), else the folder itself.
func projectFolder(_ dir: String) -> String {
    let path = (dir as NSString).expandingTildeInPath
    return (try? Git.mainRepository(of: path)) ?? path
}

/// `tly cron ...`: the host keeps and runs the scheduled tasks; this only asks it.
func cronCommand() {
    let sub = args.first.flatMap { ["ls", "add", "enable", "disable", "run", "rm"].contains($0) ? $0 : nil }
    if sub != nil { args.removeFirst() }
    let json = flag("--json")
    let stamp = DateFormatter()
    stamp.dateFormat = "yyyy-MM-dd HH:mm"
    func when(_ d: Date?) -> String { d.map(stamp.string(from:)) ?? "-" }

    switch sub ?? "ls" {
    case "ls":
        let all = flag("--all")
        let folder = projectFolder(option("--cwd") ?? FileManager.default.currentDirectoryPath)
        guard args.isEmpty else { fail("unknown argument \(args[0])") }
        let jobs = (call(connection(), Message(type: "cronList")).crons ?? []).filter { all || $0.folder == folder }
        if json { printJSON(jobs); break }
        if jobs.isEmpty { print(all ? "no scheduled tasks" : "no scheduled tasks in \(folder) (--all lists every project)") }
        for j in jobs {
            let time = j.schedule ?? "once \(when(j.at))"
            print("\(short(j.id))  \(j.enabled ? "on " : "off")  \(time.padding(toLength: 22, withPad: " ", startingAt: 0))  \(j.title)")
            print("          \(j.purpose)")
            var facts = ["next \(when(j.nextRun))", "last \(when(j.lastRun))", "runs \(j.runs)"]
            // By hand: Foundation on Linux has no abbreviatingWithTildeInPath.
            let home = NSHomeDirectory()
            if all { facts.append(j.folder == home || j.folder.hasPrefix(home + "/") ? "~" + j.folder.dropFirst(home.count) : j.folder) }
            if let e = j.lastError { facts.append(e) }
            print("          \(facts.joined(separator: "  ·  "))")
        }

    case "add":
        guard let title = option("--title") else { fail("cron add needs --title") }
        guard let purpose = option("--purpose") else { fail("cron add needs --purpose: one line on why this task exists") }
        let schedule = option("--schedule"), atText = option("--at"), inText = option("--in")
        guard [schedule, atText, inText].compactMap({ $0 }).count == 1 else { fail("give one of --schedule, --at or --in") }
        var at: Date?
        if let atText {
            guard let d = CronJob.parseAt(atText) else { fail("cannot read --at \(atText): use \"2026-12-07 09:00\" or \"09:00\"") }
            guard d > Date() else { fail("--at \(atText) has already passed") }
            at = d
        }
        if let inText {
            guard let d = CronJob.parseIn(inText) else { fail("cannot read --in \(inText): use 90s, 30m, 2h, 1d") }
            at = d
        }
        let prompt = option("--prompt")
        let command = option("--command") ?? "claude"
        let folder = projectFolder(option("--cwd") ?? FileManager.default.currentDirectoryPath)
        let disabled = flag("--disabled")
        let keepOpen = flag("--keep-open")
        guard args.isEmpty else { fail("unknown argument \(args[0])") }
        var job = CronJob(folder: folder, title: title, purpose: purpose, schedule: schedule, at: at,
                          command: command, prompt: prompt, enabled: !disabled, keepOpen: keepOpen,
                          createdBy: ProcessInfo.processInfo.environment["TERMINALY_SESSION_ID"].flatMap(UUID.init(uuidString:)))
        if let problem = job.problem { fail(problem) }
        var m = Message(type: "cronAdd")
        m.cron = job
        guard let kept = call(connection(), m).cron else { fail("the running session host is too old for scheduled tasks: restart it from Terminaly → Settings → General") }
        job = kept
        if json { printJSON(job) } else { print("\(short(job.id))  next run \(when(job.nextRun))") }

    case "enable", "disable", "run", "rm":
        guard let prefix = args.first?.lowercased() else { fail("usage: tly cron \(sub!) <id>") }
        let conn = connection()
        let matches = (call(conn, Message(type: "cronList")).crons ?? []).filter { $0.id.uuidString.lowercased().hasPrefix(prefix) }
        guard matches.count == 1 else { fail(matches.isEmpty ? "no scheduled task \(prefix)" : "ambiguous id \(prefix)") }
        var m = Message(type: ["run": "cronRun", "rm": "cronRemove"][sub!] ?? "cronSet", id: matches[0].id)
        if m.type == "cronSet" { m.enabled = sub == "enable" }
        _ = call(conn, m)

    default:
        break
    }
}

/// `tly idea ...`: the host keeps the ideas, polishes and launches them; this only asks it.
func ideaCommand() {
    let sub = args.first.flatMap { ["ls", "add", "polish", "launch", "done", "rm", "show", "say", "merge", "discard"].contains($0) ? $0 : nil }
    if sub != nil { args.removeFirst() }
    let json = flag("--json")
    let tooOld = "the running session host is too old for ideas: restart it from Terminaly → Settings → General"

    switch sub ?? "ls" {
    case "ls":
        let all = flag("--all")
        let folder = projectFolder(option("--cwd") ?? FileManager.default.currentDirectoryPath)
        guard args.isEmpty else { fail("unknown argument \(args[0])") }
        guard let every = call(connection(), Message(type: "ideaList")).ideas else { fail(tooOld) }
        let ideas = every.filter { all || $0.folder == folder }
        if json { printJSON(ideas); break }
        if ideas.isEmpty { print(all ? "no ideas" : "no ideas in \(folder) (--all lists every project)") }
        for idea in ideas {
            print("\(short(idea.id))  \(idea.state.rawValue.padding(toLength: 10, withPad: " ", startingAt: 0))  \(idea.title)")
            var facts: [String] = []
            if all { facts.append((idea.folder as NSString).lastPathComponent) }
            if let branch = idea.branch { facts.append(branch) }
            if idea.questions != nil { facts.append("the model has questions") }
            if let e = idea.error { facts.append(e) }
            if !facts.isEmpty { print("          \(facts.joined(separator: "  ·  "))") }
        }

    case "add":
        let folder = projectFolder(option("--cwd") ?? FileManager.default.currentDirectoryPath)
        let idea = Idea(folder: folder, text: args.joined(separator: " "))
        if let problem = idea.problem { fail(problem) }
        var m = Message(type: "ideaAdd")
        m.idea = idea
        guard let kept = call(connection(), m).idea else { fail(tooOld) }
        if json { printJSON(kept) } else { print(short(kept.id)) }

    case "polish", "launch", "done", "rm", "show", "say", "merge", "discard":
        guard let prefix = args.first?.lowercased() else { fail("usage: tly idea \(sub!) <id>") }
        let conn = connection()
        guard let every = call(conn, Message(type: "ideaList")).ideas else { fail(tooOld) }
        let matches = every.filter { $0.id.uuidString.lowercased().hasPrefix(prefix) }
        guard matches.count == 1 else { fail(matches.isEmpty ? "no idea \(prefix)" : "ambiguous id \(prefix)") }
        if sub == "show" {
            let idea = matches[0]
            if json { printJSON(idea); break }
            print("\(short(idea.id))  \(idea.state.rawValue)  \(idea.branch ?? idea.merged.map { "merged into \($0)" } ?? "")\n\n\(idea.text)")
            if let brief = idea.brief { print("\nBrief:\n\(brief)") }
            for note in idea.thread ?? [] { print("\n[\(note.who.rawValue)] \(note.text)") }
            if let c = idea.changes {
                print("\n\(c.commits) commits, \(c.files) files, +\(c.added) -\(c.removed)\(c.uncommitted ? ", and changes without a commit" : "")")
            }
            if let e = idea.error { print("\nError: \(e)") }
            break
        }
        if sub == "say" {
            var m = Message(type: "ideaSay", id: matches[0].id)
            m.text = args.dropFirst().joined(separator: " ")
            if m.text?.isEmpty != false { fail("usage: tly idea say <id> <text>") }
            _ = call(conn, m)
            break
        }
        if sub == "merge" || sub == "discard" {
            _ = call(conn, Message(type: sub == "merge" ? "ideaMerge" : "ideaDiscard", id: matches[0].id))
            // Git works elsewhere and the outcome comes later: wait for it, to say how it went.
            for _ in 0..<300 {
                usleep(200_000)
                guard let now = call(conn, Message(type: "ideaList")).ideas?.first(where: { $0.id == matches[0].id }) else { break }
                if now.state == .merging { continue }
                if let error = now.error { fail(error) }
                print(sub == "merge" ? "merged into \(now.merged ?? "?")" : "discarded")
                break
            }
            break
        }
        var m = Message(type: ["polish": "ideaPolish", "launch": "ideaLaunch", "rm": "ideaRemove"][sub!] ?? "ideaSet", id: matches[0].id)
        if m.type == "ideaSet" {
            var idea = matches[0]
            idea.state = .done
            m.idea = idea
        }
        _ = call(conn, m)

    default:
        break
    }
}
