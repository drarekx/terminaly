import Foundation

/// An idea for a project, written down in a line or two wherever its author is. A model turns it into a
/// brief (`polish`), and launching it starts an agent on that brief in its own worktree and branch, which
/// commits there and stops. Kept by the host in `ideas.json` of the state dir; the app, the web and the CLI
/// (`tly idea`) only ask the host.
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
        case done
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

    /// What the polishing model is asked. It runs in the project's folder and may read it.
    public var polishPrompt: String {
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
        that says only \(Self.questionsMark) and then the questions, three at most.

        The idea:
        \(text)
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

    /// What the agent is started with: the brief, and how to hand the work over.
    public var launchPrompt: String {
        """
        \(brief ?? text)

        How to work: you are in a git worktree of the project\(branch.map { ", on the branch \($0)" } ?? ""), made for this task. \
        Nobody is watching: decide the small things yourself and say what you decided. When it works, commit your \
        work on this branch with a clear message. Do not push, do not switch branches and do not merge. End with a \
        short report: what you changed, what you ran and its result, and what is left open.
        """
    }
}
