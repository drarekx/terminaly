import Foundation
import TerminalyKit

/// The ideas of every project. Everything on the daemon queue; the model that polishes one and the git
/// that makes its worktree run elsewhere and come back.
final class IdeaStore {
    private(set) var ideas: [Idea] = []
    var onChange: (() -> Void)?

    static var url: URL { TerminalyPaths.stateDir.appendingPathComponent("ideas.json") }

    func load() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: Self.url), let saved = try? dec.decode([Idea].self, from: data) { ideas = saved }
        // Whatever was polishing or launching them died with the last host.
        for i in ideas.indices where ideas[i].state == .polishing || ideas[i].state == .launching {
            ideas[i].state = ideas[i].brief == nil ? .new : .ready
        }
        for i in ideas.indices where ideas[i].state == .merging { ideas[i].state = .launched }
    }

    private func changed() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(ideas) {
            try? data.write(to: Self.url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.url.path)
        }
        onChange?()
    }

    func idea(_ id: UUID) -> Idea? { ideas.first { $0.id == id } }

    func add(_ new: Idea) -> Result<Idea, CronError> {
        var idea = Idea(id: new.id, folder: new.folder, text: new.text.trimmingCharacters(in: .whitespacesAndNewlines))
        if let problem = idea.problem { return .failure(CronError(problem)) }
        if ideas.count >= Idea.maxIdeas { return .failure(CronError("too many ideas (\(Idea.maxIdeas)): delete the ones that are done")) }
        if ideas.contains(where: { $0.id == idea.id }) { idea.id = UUID() }
        ideas.append(idea)
        changed()
        return .success(idea)
    }

    /// The text and the brief as edited, and done or not. nil, or why not.
    func edit(_ new: Idea) -> String? {
        guard let i = ideas.firstIndex(where: { $0.id == new.id }) else { return "no such idea" }
        var idea = ideas[i]
        if [.polishing, .launching, .merging].contains(idea.state) { return "wait: the idea is being worked on" }
        let text = new.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let brief = new.brief?.trimmingCharacters(in: .whitespacesAndNewlines)
        // The questions were about the text as it was.
        if text != idea.text { idea.questions = nil }
        idea.text = text
        idea.brief = brief?.isEmpty == false ? brief : nil
        if let problem = idea.problem { return problem }
        switch (idea.state, new.state) {
        case (.launched, .done), (.ready, .done), (.new, .done): idea.state = .done
        case (.launched, _): break
        case (.done, .done): break
        default: idea.state = idea.brief == nil ? .new : .ready
        }
        idea.error = nil
        idea.updatedAt = Date()
        ideas[i] = idea
        changed()
        return nil
    }

    func remove(_ id: UUID) -> Bool {
        guard let i = ideas.firstIndex(where: { $0.id == id }) else { return false }
        ideas.remove(at: i)
        changed()
        return true
    }

    func update(_ id: UUID, _ change: (inout Idea) -> Void) {
        guard let i = ideas.firstIndex(where: { $0.id == id }) else { return }
        change(&ideas[i])
        ideas[i].updatedAt = Date()
        changed()
    }

    // MARK: Polishing

    /// The command the idea's prompt is given to; it prints the brief. `TERMINALY_IDEA_POLISH` for tests.
    static var polishCommand: String {
        ProcessInfo.processInfo.environment["TERMINALY_IDEA_POLISH"] ?? "claude -p"
    }

    /// The agent an idea is launched with. `TERMINALY_IDEA_AGENT` for tests.
    static var agentCommand: String {
        ProcessInfo.processInfo.environment["TERMINALY_IDEA_AGENT"] ?? "claude"
    }

    static let polishTimeout: TimeInterval = 300

    /// Blocks until the model answers: never on the daemon queue. Through the user's interactive shell, as
    /// sessions are, so the command is found the same way.
    /// `resume` goes on with the model's earlier conversation about the idea, which remembers what it read
    /// of the project; `session` names a new one, to go on with later.
    static func runPolish(_ idea: Idea, prompt: String, resume: String? = nil, session: String? = nil) -> Result<String, CronError> {
        let flags = resume.map { "--resume \(HostedSession.shellQuote($0)) " } ?? session.map { "--session-id \(HostedSession.shellQuote($0)) " } ?? ""
        // A container may have no SHELL and no zsh.
        let shell = ProcessInfo.processInfo.environment["SHELL"]
            ?? ["/bin/zsh", "/bin/bash"].first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/bin/sh"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: shell)
        p.arguments = ["-i", "-c", "printf '\\n%s\\n' \(HostedSession.shellQuote(Idea.outputMark)); \(polishCommand) \(flags)\(HostedSession.shellQuote(prompt))"]
        p.currentDirectoryURL = URL(fileURLWithPath: FileManager.default.fileExists(atPath: idea.folder) ? idea.folder : NSHomeDirectory())
        var env = ProcessInfo.processInfo.environment
        // A shell that asks whether to update itself would wait for an answer nobody gives.
        env["DISABLE_AUTO_UPDATE"] = "true"
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return .failure(CronError("could not run \(polishCommand): \(error.localizedDescription)")) }
        let late = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + polishTimeout, execute: late)
        // Both pipes drained while it runs, or a long output would block it.
        var errData = Data()
        let group = DispatchGroup()
        DispatchQueue.global().async(group: group) { errData = err.fileHandleForReading.readDataToEndOfFile() }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        p.waitUntilExit()
        late.cancel()
        let text = String(decoding: data, as: UTF8.self)
        guard p.terminationStatus == 0 else {
            if p.terminationReason == .uncaughtSignal { return .failure(CronError("the model did not answer in \(Int(polishTimeout / 60)) minutes")) }
            let said = Idea.parsePolish(text).brief ?? String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(CronError(said.isEmpty ? "\(polishCommand) ended with status \(p.terminationStatus)" : String(said.suffix(400))))
        }
        return .success(text)
    }

    /// Blocks on git: never on the daemon queue. The worktree and its branch, from the commit the project
    /// is on; a folder that is not a repository is worked in as it is.
    static func prepareWorktree(for idea: Idea) -> Result<(cwd: String, repo: String, branch: String?), CronError> {
        guard FileManager.default.fileExists(atPath: idea.folder) else { return .failure(CronError("the folder is gone: \(idea.folder)")) }
        guard let repo = try? Git.mainRepository(of: idea.folder) else { return .success((idea.folder, idea.folder, nil)) }
        let branch = idea.branch ?? idea.branchName
        do {
            // Launched again: its worktree is still there, with what the first run did.
            let path = Git.worktreePath(repo: repo, branch: branch)
            if FileManager.default.fileExists(atPath: path) { return .success((path, repo, branch)) }
            let base = try? Git.runSync(["rev-parse", "HEAD"], in: idea.folder)
            return .success((try Git.addWorktreeSync(repo: repo, branch: branch, base: base), repo, branch))
        } catch {
            return .failure(CronError(error.localizedDescription))
        }
    }

    // MARK: Its branch

    /// Blocks on git. What the idea's branch holds that the project's folder does not, and whether the
    /// agent left work without a commit.
    static func changes(of idea: Idea) -> Idea.Changes? {
        guard let branch = idea.branch else { return nil }
        guard let count = try? Git.runSync(["rev-list", "--count", "HEAD..\(branch)"], in: idea.folder) else { return nil }
        let stat = Idea.parseShortstat((try? Git.runSync(["diff", "--shortstat", "HEAD...\(branch)"], in: idea.folder)) ?? "")
        let loose = idea.worktree.flatMap { try? Git.runSync(["status", "--porcelain"], in: $0) } ?? ""
        return Idea.Changes(commits: Int(count.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0, files: stat.files,
                            added: stat.added, removed: stat.removed,
                            uncommitted: !loose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// Blocks on git. Merges the idea's branch into the one the project's folder is on, then removes its
    /// worktree and the branch. Nothing is forced: anything in the way stops it and leaves all as it was.
    /// The branch it went into.
    static func merge(_ idea: Idea) -> Result<String, CronError> {
        guard let branch = idea.branch, let repo = try? Git.mainRepository(of: idea.folder) else {
            return .failure(CronError("the idea has no branch to merge"))
        }
        func git(_ args: [String], in dir: String) -> String? {
            (try? Git.runSync(args, in: dir))?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let worktree = idea.worktree.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
        if let worktree, git(["status", "--porcelain"], in: worktree)?.isEmpty != true {
            return .failure(CronError("the agent left changes without a commit: tell it to commit them, or look at them in its session"))
        }
        guard let count = git(["rev-list", "--count", "HEAD..\(branch)"], in: idea.folder) else {
            return .failure(CronError("the branch \(branch) is gone"))
        }
        if count == "0" { return .failure(CronError("nothing to merge: the branch has no commits of its own")) }
        if git(["status", "--porcelain", "-uno"], in: idea.folder)?.isEmpty != true {
            return .failure(CronError("the project has changes without a commit: commit or stash them first"))
        }
        let target = git(["branch", "--show-current"], in: idea.folder).flatMap { $0.isEmpty ? nil : $0 } ?? "HEAD"
        do {
            _ = try Git.runSync(["merge", "--no-edit", branch], in: idea.folder)
        } catch {
            _ = try? Git.runSync(["merge", "--abort"], in: idea.folder)
            return .failure(CronError("\(branch) does not merge cleanly into \(target): merge it by hand"))
        }
        // Merged: what is left of them is only clutter, and a failure here loses nothing.
        if let worktree { _ = try? Git.runSync(["worktree", "remove", worktree], in: repo) }
        _ = try? Git.runSync(["branch", "-d", branch], in: repo)
        return .success(target)
    }

    /// Blocks on git. Throws the idea's work away: its worktree, with whatever is in it, and its branch.
    static func discard(_ idea: Idea) -> CronError? {
        guard let branch = idea.branch, let repo = try? Git.mainRepository(of: idea.folder) else { return nil }
        if let worktree = idea.worktree, FileManager.default.fileExists(atPath: worktree) {
            do { _ = try Git.runSync(["worktree", "remove", "--force", worktree], in: repo) }
            catch { return CronError("could not remove its worktree: \(error.localizedDescription)") }
        }
        _ = try? Git.runSync(["branch", "-D", branch], in: repo)
        return nil
    }
}
