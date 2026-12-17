import Foundation

/// An idea for a project, written down in a line or two wherever its author is. A model turns it into a
/// brief (`polish`), and launching it starts an agent on that brief in its own worktree and branch, which
/// commits there and stops. Kept by the host in `ideas.json` of the state dir; the app, the web and the CLI
/// (`tly idea`) only ask the host.
///
/// An idea is worked on from where it is written: what its author says next (`thread`) goes to the model
/// while there is only a brief, and to the agent once it is launched. Its branch is merged or thrown away
/// from there too.
public struct Idea: Codable, Hashable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable {
        /// Written down. `questions` may hold what the model asked instead of guessing.
        case new
        case polishing
        /// Has a brief, by the model or by hand.
        case ready
        case launching
        /// Its session exists (id = the idea's): running, or stopped and waiting for a review.
        case launched
        /// Git is merging its branch or throwing it away.
        case merging
        case done
    }

    /// Something said about the idea after it was written: by its author, by the model that polishes it
    /// (its questions) or by the agent that builds it (the report of a turn).
    public struct Note: Codable, Hashable, Sendable {
        public enum Who: String, Codable, Sendable { case me, model, agent }
        public var who: Who
        public var text: String
        public var at: Date

        public init(who: Who, text: String, at: Date = Date()) {
            self.who = who
            self.text = text
            self.at = at
        }
    }

    /// What its branch holds that the project does not.
    public struct Changes: Codable, Hashable, Sendable {
        public var commits: Int
        public var files: Int
        public var added: Int
        public var removed: Int
        /// Work the agent left without a commit in its worktree.
        public var uncommitted: Bool

        public init(commits: Int, files: Int, added: Int, removed: Int, uncommitted: Bool) {
            self.commits = commits
            self.files = files
            self.added = added
            self.removed = removed
            self.uncommitted = uncommitted
        }
    }

    /// Also the id of the session that develops it.
    public var id: UUID
    /// The project it belongs to, and the repository the worktree is made in.
    public var folder: String
    /// As its author wrote it.
    public var text: String
    /// What the agent is given. Without one, the idea as written.
    public var brief: String?
    public var questions: String?
    public var state: State
    /// Why the last polish or launch failed.
    public var error: String?
    public var branch: String?
    /// Where its agent works: the worktree of `branch`, or the project's folder without git.
    public var worktree: String?
    public var thread: [Note]?
    /// The conversations to go on with: the polishing model's and the agent's.
    public var polishSession: String?
    public var agentSession: String?
    public var changes: Changes?
    /// The branch its work was merged into.
    public var merged: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), folder: String, text: String, createdAt: Date = Date()) {
        self.id = id
        self.folder = folder
        self.text = text
        self.state = .new
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    /// Lenient: a page that writes an idea down sends its folder and text, and the host fills in the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        folder = try c.decode(String.self, forKey: .folder)
        text = try c.decode(String.self, forKey: .text)
        brief = try c.decodeIfPresent(String.self, forKey: .brief)
        questions = try c.decodeIfPresent(String.self, forKey: .questions)
        state = try c.decodeIfPresent(State.self, forKey: .state) ?? .new
        error = try c.decodeIfPresent(String.self, forKey: .error)
        branch = try c.decodeIfPresent(String.self, forKey: .branch)
        worktree = try c.decodeIfPresent(String.self, forKey: .worktree)
        thread = try c.decodeIfPresent([Note].self, forKey: .thread)
        polishSession = try c.decodeIfPresent(String.self, forKey: .polishSession)
        agentSession = try c.decodeIfPresent(String.self, forKey: .agentSession)
        changes = try c.decodeIfPresent(Changes.self, forKey: .changes)
        merged = try c.decodeIfPresent(String.self, forKey: .merged)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }

    public static let maxIdeas = 500
    public static let maxLength = 20_000

    /// What is wrong with it, or nil.
    public var problem: String? {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "an idea needs some text" }
        if text.count > Self.maxLength || (brief?.count ?? 0) > Self.maxLength { return "the idea is too long" }
        if !folder.hasPrefix("/") { return "an idea needs the folder of its project" }
        return nil
    }

    /// Its first line, short: the name of its session.
    public var title: String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return line.count > 48 ? String(line.prefix(47)).trimmingCharacters(in: .whitespaces) + "…" : line
    }

    /// `idea/dark-mode-1a2b`: readable, and the id's start keeps two ideas with the same words apart.
    public var branchName: String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        var slug = ""
        for scalar in folded.unicodeScalars {
            let isWord = scalar.isASCII && (CharacterSet.lowercaseLetters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar))
            if isWord { slug.unicodeScalars.append(scalar) } else if !slug.hasSuffix("-") && !slug.isEmpty { slug.append("-") }
            if slug.count >= 32 { break }
        }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let tail = String(id.uuidString.prefix(4)).lowercased()
        return slug.isEmpty ? "idea/\(tail)" : "idea/\(slug)-\(tail)"
    }

    public static let maxNotes = 40
    public static let maxNoteLength = 8000

    /// Adds to the thread, which keeps its last notes.
    public mutating func note(_ who: Note.Who, _ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let kept = text.count > Self.maxNoteLength ? String(text.prefix(Self.maxNoteLength)) + "…" : text
        thread = Array(((thread ?? []) + [Note(who: who, text: kept)]).suffix(Self.maxNotes))
    }

    /// What the polishing model is asked. It runs in the project's folder and may read it.
    public var polishPrompt: String {
        """
        \(Self.polishRules)

        The idea:
        \(text)
        """
    }

    /// The same, after its author said something more: an answer to the model's questions, or what to
    /// change in the brief. Whole, so it also stands in a conversation that could not be gone on with.
    public func refinePrompt(_ message: String) -> String {
        var parts = [Self.polishRules, "The idea:\n\(text)"]
        if let brief { parts.append("The brief so far:\n\(brief)") }
        let said = (thread ?? []).filter { $0.who != .agent }.suffix(8)
            .map { "\($0.who == .me ? "Author" : "You"): \($0.text)" }
        if !said.isEmpty { parts.append("What was said since:\n\(said.joined(separator: "\n\n"))") }
        parts.append("Its author now says:\n\(message)\n\nReply with the whole brief again, with that taken in.")
        return parts.joined(separator: "\n\n")
    }

    static var polishRules: String {
        """
        You turn a rough idea for the project in this folder into a brief for a coding agent. The agent will \
        build it on its own, in a git worktree of this repository, and nobody will be there to answer it.

        Read the project's instructions (CLAUDE.md, README) and only the files you need to place the idea. \
        Do not change, create or run anything.

        Reply with the brief and nothing else, in the language the idea is written in, in this shape:

        Goal: what to build and why, in one or two sentences.
        Scope: the files or areas to touch, and what stays out.
        Steps: a short list.
        Check: the command or test that shows it works.

        Keep it as small as the idea: do not add features its author did not ask for.

        If it cannot be built without a decision only its author can make, reply instead with a first line \
        that says only \(Self.questionsMark) and then the questions, three at most, numbered.
        """
    }

    public static let questionsMark = "QUESTIONS"
    /// Printed before the model runs: what the user's shell says while it starts is not the answer.
    public static let outputMark = "<<<terminaly-idea>>>"

    /// The model's reply: a brief, or the questions it asked.
    public static func parsePolish(_ output: String) -> (brief: String?, questions: String?) {
        var text = output
        if let mark = text.range(of: outputMark, options: .backwards) { text = String(text[mark.upperBound...]) }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return (nil, nil) }
        let lines = text.components(separatedBy: .newlines)
        let first = lines[0].trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*#:`")))
        if first.uppercased() == questionsMark {
            let rest = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return (nil, rest.isEmpty ? nil : rest)
        }
        return (text, nil)
    }

    /// The model's questions one by one, to answer each in its place: a numbered or bulleted line starts
    /// one and the lines after it belong to it.
    public static func splitQuestions(_ text: String) -> [String] {
        var out: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            let starts = trimmed.range(of: #"^(\d+[.)]|[-*•])\s+"#, options: .regularExpression) != nil
            if starts || out.isEmpty { out.append(trimmed) } else { out[out.count - 1] += "\n" + trimmed }
        }
        return out
    }

    /// The answers next to what was asked, as one message for the model. nil without any answer.
    public static func answers(to questions: [String], _ answers: [String]) -> String? {
        let pairs = zip(questions, answers).compactMap { q, a -> String? in
            let a = a.trimmingCharacters(in: .whitespacesAndNewlines)
            return a.isEmpty ? nil : "\(q)\n→ \(a)"
        }
        return pairs.isEmpty ? nil : pairs.joined(separator: "\n\n")
    }

    /// `git diff --shortstat`: " 3 files changed, 40 insertions(+), 2 deletions(-)".
    public static func parseShortstat(_ text: String) -> (files: Int, added: Int, removed: Int) {
        func number(before word: String) -> Int {
            guard let r = text.range(of: #"(\d+) "# + word, options: .regularExpression) else { return 0 }
            return Int(text[r].prefix { $0.isNumber }) ?? 0
        }
        return (number(before: "file"), number(before: "insertion"), number(before: "deletion"))
    }

    /// What the agent is told when its author says something more and its conversation cannot be gone on
    /// with: the task again, so the message stands on its own.
    public func followPrompt(_ message: String) -> String {
        """
        \(message)

        This is about work already started here, on this task:
        \(brief ?? text)

        \(workRules)
        """
    }

    /// What the agent is started with: the brief, and how to hand the work over.
    public var launchPrompt: String {
        """
        \(brief ?? text)

        \(workRules)
        """
    }

    private var workRules: String {
        """
        How to work: you are in a git worktree of the project\(branch.map { ", on the branch \($0)" } ?? ""), made for this task. \
        Nobody is watching: decide the small things yourself and say what you decided. When it works, commit your \
        work on this branch with a clear message. Do not push, do not switch branches and do not merge. End with a \
        short report: what you changed, what you ran and its result, and what is left open.
        """
    }
}
