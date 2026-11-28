import Foundation

/// Docker Sandboxes (`sbx`): an agent in its own microVM, with the session's folder as its workspace.
/// A sandbox outlives the session that shows it, so a session only keeps its name: starting the
/// session again reopens that sandbox instead of creating another one.
public enum Sandbox {
    public static let agents = ["claude", "codex"]

    /// The `sbx` binary: `TERMINALY_SBX` (tests use a fake one), or the one on the `PATH`. The services run
    /// with a short `PATH`, so the usual install folders are looked at too.
    public static var executable: String? {
        let env = ProcessInfo.processInfo.environment
        if let forced = env["TERMINALY_SBX"] {
            return FileManager.default.isExecutableFile(atPath: forced) ? forced : nil
        }
        let dirs = (env["PATH"] ?? "").split(separator: ":").map(String.init)
            + ["/usr/local/bin", "/usr/bin", NSHomeDirectory() + "/.local/bin"]
        return dirs.map { $0 + "/sbx" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Whether sandboxes can be offered: `sbx` is installed and, on Linux, this user may use KVM
    /// (the microVMs need it; a container has none).
    public static var available: Bool {
        guard executable != nil else { return false }
        if ProcessInfo.processInfo.environment["TERMINALY_SBX"] != nil { return true }
        #if os(Linux)
        return access("/dev/kvm", R_OK | W_OK) == 0
        #else
        return true
        #endif
    }

    /// Lowercase letters, digits and single hyphens.
    public static func sanitize(_ s: String) -> String {
        var out = ""
        for c in s.lowercased().unicodeScalars {
            let ok = (c.value >= 97 && c.value <= 122) || (c.value >= 48 && c.value <= 57)
            if ok { out.unicodeScalars.append(c) } else if !out.isEmpty && !out.hasSuffix("-") { out += "-" }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out
    }

    /// A name `sbx` accepts and that cannot be taken for an agent (`sbx run claude` creates a new sandbox).
    public static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 60 && name == sanitize(name) && !agents.contains(name)
    }

    /// Unique and stable: the folder's name plus the start of the session id.
    public static func defaultName(folder: String, session: UUID) -> String {
        let base = String(sanitize(URL(fileURLWithPath: folder).lastPathComponent).prefix(40))
        let suffix = String(session.uuidString.lowercased().prefix(8))
        let trimmed = sanitize(base)
        return trimmed.isEmpty ? "tly-\(suffix)" : "\(trimmed)-\(suffix)"
    }

    private static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private static func shellWord(_ path: String) -> String {
        path.allSatisfy({ $0.isLetter || $0.isNumber || "/._-".contains($0) }) ? path : quoted(path)
    }

    private static var shellName: String { executable.map(shellWord) ?? "sbx" }

    /// Before the sbx command of a session when the status bridge is registered: `tly sbx-load NAME` waits in
    /// the background for the sandbox to be up and loads the bridge into it (`sbx mcp load`, the way
    /// checked against sbx 0.54.1). In a subshell, so the session's shell has no job to report on.
    private static func loader(_ name: String, tly: String?) -> String {
        tly.map { "(\(shellWord($0)) sbx-load \(name) &); " } ?? ""
    }

    /// The `tly` to load the bridge with, when the bridge is registered; pass it to the two commands below.
    public static func bridgeLoader(tlyPath: String) -> String? {
        DaemonConfig.load().sandboxBridge == true ? tlyPath : nil
    }

    /// The command of a session that creates the sandbox, in the session's folder.
    public static func createCommand(name: String, agent: String, memory: String? = nil, cpus: String? = nil,
                                     bridgeTly: String? = nil) -> String {
        var parts = [shellName, "run", "--name", name]
        if let memory { parts += ["--memory", quoted(memory)] }
        if let cpus { parts += ["--cpus", quoted(cpus)] }
        return loader(name, tly: bridgeTly) + (parts + [agent]).joined(separator: " ")
    }

    /// The command of a session that goes back into an existing sandbox.
    public static func reopenCommand(name: String, bridgeTly: String? = nil) -> String {
        loader(name, tly: bridgeTly) + "\(shellName) run \(name)"
    }

    public struct Info: Sendable, Equatable {
        public var name: String
        public var agent: String?
        public var status: String?
        public var workspaces: [String]
    }

    public struct Failure: Error, LocalizedError {
        public let message: String
        public init(message: String) { self.message = message }
        public var errorDescription: String? { message }
    }

    /// `sbx ls --format json`. Read leniently: the list may be the document itself or a field of it, and
    /// a workspace may be a path or an object that holds one.
    public static func parseList(_ data: Data) -> [Info] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var rows = json as? [[String: Any]]
        if rows == nil, let obj = json as? [String: Any] {
            rows = obj.keys.sorted().compactMap { obj[$0] as? [[String: Any]] }.first
        }
        return (rows ?? []).compactMap { row in
            guard let name = row["name"] as? String, !name.isEmpty else { return nil }
            var paths: [String] = []
            for key in ["workspaces", "workspace"] {
                let items = (row[key] as? [Any]) ?? (row[key].map { [$0] } ?? [])
                for item in items {
                    if let s = item as? String { paths.append(s) }
                    else if let o = item as? [String: Any],
                            let s = ["path", "host_path", "hostPath", "source"].compactMap({ o[$0] as? String }).first { paths.append(s) }
                }
            }
            return Info(name: name, agent: row["agent"] as? String, status: row["status"] as? String, workspaces: paths)
        }
    }

    @discardableResult
    private static func run(_ arguments: [String]) throws -> Data {
        guard let path = executable else { throw Failure(message: "sbx is not installed") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        // Never a terminal: a command that asks a question fails instead of waiting for an answer.
        p.standardInput = FileHandle.nullDevice
        try p.run()
        // Both pipes drained while it runs, or a long output would block it.
        var errData = Data()
        let group = DispatchGroup()
        DispatchQueue.global().async(group: group) { errData = err.fileHandleForReading.readDataToEndOfFile() }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let text = String(decoding: errData.isEmpty ? data : errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure(message: text.isEmpty ? "sbx \(arguments.first ?? "") failed (\(p.terminationStatus))" : String(text.suffix(400)))
        }
        return data
    }

    public static func list() throws -> [Info] { parseList(try run(["ls", "--format", "json"])) }
    public static func stop(_ name: String) throws { try run(["stop", name]) }
    /// `--force`: sbx asks on the terminal and there is none here; the caller has already confirmed.
    public static func remove(_ name: String) throws { try run(["rm", "--force", name]) }

    /// The agent of a session from before sandboxes were tracked: `sbx run claude` as its whole command.
    public static func legacyAgent(command: String) -> String? {
        let words = command.split(separator: " ").map(String.init)
        guard words.count == 3, words[0] == executable || URL(fileURLWithPath: words[0]).lastPathComponent == "sbx",
              words[1] == "run", agents.contains(words[2]) else { return nil }
        return words[2]
    }

    /// The sandbox a saved session must go back into when it is started again; nil when it is not a
    /// sandbox session. Throws when its sandbox is gone: `sbx run NAME` would fail, or make another one.
    /// A session from before sandboxes were tracked adopts the sandbox of its folder when exactly one
    /// fits; the caller saves the name. `taken`: the sandboxes other saved sessions already show.
    /// Runs sbx: not on the main thread or a serial queue.
    public static func reopenName(sandbox: String?, command: String, folder: String?, taken: Set<String>) throws -> String? {
        let legacy = sandbox == nil ? legacyAgent(command: command) : nil
        guard sandbox != nil || legacy != nil, available else { return sandbox }
        // If sbx cannot be asked, a session that knows its sandbox still tries it.
        guard let all = try? list() else { return sandbox }
        if let name = sandbox {
            guard all.contains(where: { $0.name == name }) else {
                throw Failure(message: "the sandbox \(name) no longer exists: delete this session, or create a new one")
            }
            return name
        }
        guard let folder = folder.map(canonical) else { return nil }
        let fits = all.filter { box in
            !taken.contains(box.name) && (box.agent ?? legacy) == legacy && box.workspaces.contains { canonical($0) == folder }
        }
        return fits.count == 1 ? fits[0].name : nil
    }

    /// Folders are compared with symlinks resolved: sbx and the app may name the same one differently.
    public static func canonical(_ path: String) -> String {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// The name `tly sbx-bridge` is registered under in sbx.
    public static let bridgeName = "terminaly"
    /// `--command` is the executable alone; its arguments go in `--args`, separated by commas.
    public static func addBridge(executable: String) throws {
        try run(["mcp", "add", bridgeName, "--command", executable, "--args", "sbx-bridge"])
    }
    /// Whether sbx has the bridge, however it got there (by hand too): a line of `sbx mcp ls` names it.
    public static func bridgeRegistered() throws -> Bool {
        String(decoding: try run(["mcp", "ls"]), as: UTF8.self).split(whereSeparator: \.isNewline).contains { line in
            line.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }).contains { $0 == bridgeName }
        }
    }
    /// Into a sandbox that is running.
    public static func loadBridge(into sandbox: String) throws { try run(["mcp", "load", bridgeName, "--sandbox", sandbox]) }
    public static func removeBridge() throws { try run(["mcp", "rm", "--force", bridgeName]) }
}
