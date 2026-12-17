import AppKit
import Foundation
import TerminalyKit

/// Ideas of the projects. The session host keeps them (`ideas.json`), asks the model to polish them and
/// launches them; the app shows the list the host sends and asks it for every change, like `tly idea` does.
extension AppStore {
    /// What an idea shows: its own state or, once launched, what its session is doing.
    enum IdeaStage: String {
        case new, polishing, ready, launching, running, needsInput, review, merging, done

        var label: String {
            switch self {
            case .new: String(localized: "Written down")
            case .polishing: String(localized: "Polishing…")
            case .ready: String(localized: "Ready to launch")
            case .launching: String(localized: "Launching…")
            case .running: String(localized: "In progress")
            case .needsInput: String(localized: "Needs input")
            case .review: String(localized: "To review")
            case .merging: String(localized: "Finishing…")
            case .done: String(localized: "Done")
            }
        }

        /// What needs its author first.
        var order: Int {
            [.needsInput, .review, .running, .merging, .launching, .polishing, .ready, .new, .done].firstIndex(of: self) ?? 0
        }
    }

    func stage(of idea: Idea) -> IdeaStage {
        switch idea.state {
        case .new: return .new
        case .polishing: return .polishing
        case .ready: return .ready
        case .launching: return .launching
        case .done: return .done
        case .merging: return .merging
        case .launched:
            // Its session has the idea's id: in progress while it runs, to review once it has stopped.
            guard let session = session(idea.id), session.status != .exited else { return .review }
            return session.status == .needsInput ? .needsInput : .running
        }
    }

    func ideas(in project: Project) -> [Idea] {
        ideas.filter { $0.folder == project.path }.sorted {
            let (a, b) = (stage(of: $0).order, stage(of: $1).order)
            return a != b ? a < b : $0.createdAt > $1.createdAt
        }
    }

    func refreshIdeas() {
        terminals.client.request(Message(type: "ideaList"), timeout: TerminalRegistry.replyTimeout) { [weak self] reply in
            guard let self else { return }
            if let error = reply.error {
                // A host from before ideas keeps running after an update until it is restarted.
                self.ideasUnsupported = error.hasPrefix("unknown request")
                return
            }
            self.ideasUnsupported = false
            self.ideas = reply.ideas ?? []
        }
    }

    func addIdea(_ text: String, to project: Project) {
        var m = Message(type: "ideaAdd")
        m.idea = Idea(folder: project.path, text: text)
        ideaRequest(m)
    }

    /// Its text, its brief, and done or not, as they are in `idea`.
    func editIdea(_ idea: Idea) {
        var m = Message(type: "ideaSet")
        m.idea = idea
        ideaRequest(m)
    }

    func polishIdea(_ id: UUID) {
        ideaRequest(Message(type: "ideaPolish", id: id))
    }

    func launchIdea(_ id: UUID) {
        ideaRequest(Message(type: "ideaLaunch", id: id))
    }

    /// What its author says next: to the model while there is only a brief, to its agent once launched.
    func sayToIdea(_ id: UUID, _ text: String) {
        var m = Message(type: "ideaSay", id: id)
        m.text = text
        ideaRequest(m)
    }

    func mergeIdea(_ id: UUID) {
        ideaRequest(Message(type: "ideaMerge", id: id))
    }

    func discardIdea(_ id: UUID) {
        ideaRequest(Message(type: "ideaDiscard", id: id))
    }

    func confirmMergeIdea(_ idea: Idea) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Merge “\(idea.title)” into the project?")
        alert.informativeText = String(localized: "Its branch is merged into the one the project's folder is on, and its worktree, its branch and its session are removed. Nothing is pushed. If it does not merge cleanly, nothing changes.")
        alert.addButton(withTitle: String(localized: "Merge"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { mergeIdea(idea.id) }
    }

    func confirmDiscardIdea(_ idea: Idea) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Discard the work on “\(idea.title)”?")
        alert.informativeText = String(localized: "Its worktree, its branch and its session are deleted, with everything the agent did. The idea and its brief stay, to launch again. This cannot be undone.")
        alert.addButton(withTitle: String(localized: "Discard"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { discardIdea(idea.id) }
    }

    /// "2 commits · 3 files · +40 −2".
    func changesLabel(_ c: Idea.Changes) -> String {
        var parts = [c.commits == 1 ? String(localized: "1 commit") : String(localized: "\(c.commits) commits")]
        if c.files > 0 {
            parts.append(c.files == 1 ? String(localized: "1 file") : String(localized: "\(c.files) files"))
            parts.append("+\(c.added) −\(c.removed)")
        }
        if c.uncommitted { parts.append(String(localized: "changes without a commit")) }
        return parts.joined(separator: " · ")
    }

    /// The list the host sent. A polish that ended while nobody was looking at the ideas says so.
    func applyIdeas(_ new: [Idea]) {
        let old = ideas
        ideas = new
        for idea in new {
            guard old.first(where: { $0.id == idea.id })?.state == .polishing, idea.state != .polishing,
                  let project = projects.first(where: { $0.path == idea.folder }),
                  !(NSApp.isActive && ideasProjectID == project.id) else { continue }
            let body = idea.error ?? (idea.questions != nil ? String(localized: "The model has questions")
                                                            : String(localized: "The brief is ready"))
            Notifier.post(title: "\(idea.title) · \(project.name)", body: body, id: "idea-\(idea.id.uuidString)",
                          info: ["ideasProjectID": project.id.uuidString])
        }
    }

    func removeIdea(_ id: UUID) {
        ideaRequest(Message(type: "ideaRemove", id: id))
    }

    func confirmRemoveIdea(_ idea: Idea) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Delete the idea “\(idea.title)”?")
        alert.informativeText = String(localized: "Its session and its branch, if it was launched, stay in the project.")
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { removeIdea(idea.id) }
    }

    private func ideaRequest(_ m: Message) {
        terminals.client.request(m, timeout: TerminalRegistry.replyTimeout) { [weak self] reply in
            self?.ideaError = reply.error
        }
    }
}
