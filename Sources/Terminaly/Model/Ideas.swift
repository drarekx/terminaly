import AppKit
import Foundation
import TerminalyKit

/// Ideas of the projects. The session host keeps them (`ideas.json`), asks the model to polish them and
/// launches them; the app shows the list the host sends and asks it for every change, like `tly idea` does.
extension AppStore {
    /// What an idea shows: its own state or, once launched, what its session is doing.
    enum IdeaStage: String {
        case new, polishing, ready, launching, running, needsInput, review, done

        var label: String {
            switch self {
            case .new: String(localized: "Written down")
            case .polishing: String(localized: "Polishing…")
            case .ready: String(localized: "Ready to launch")
            case .launching: String(localized: "Launching…")
            case .running: String(localized: "In progress")
            case .needsInput: String(localized: "Needs input")
            case .review: String(localized: "To review")
            case .done: String(localized: "Done")
            }
        }

        /// What needs its author first.
        var order: Int {
            [.needsInput, .review, .running, .launching, .polishing, .ready, .new, .done].firstIndex(of: self) ?? 0
        }
    }

    func stage(of idea: Idea) -> IdeaStage {
        switch idea.state {
        case .new: return .new
        case .polishing: return .polishing
        case .ready: return .ready
        case .launching: return .launching
        case .done: return .done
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
