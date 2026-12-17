import AppKit
import SwiftUI
import TerminalyKit

/// "Ideas…" of a project: what its author would like done in it, written down in a line or two. A model
/// turns an idea into a brief (Polish), and Launch starts an agent on it in its own branch and worktree.
struct IdeasView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let project: Project
    /// Snapshot mode passes made-up ideas instead of asking the host.
    var preview: [Idea]? = nil

    @State private var draft = ""
    @FocusState private var draftFocused: Bool

    private var ideas: [Idea] { preview ?? store.ideas(in: project) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if !(store.ideasUnsupported && preview == nil) { composer }
            Divider().overlay(Theme.hairline)
            content
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 480)
            if let error = store.ideaError {
                Text(error)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.removed)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text("Polish has a model turn the idea into a brief. Launch starts an agent on it in its own branch: it commits there and stops. Go on with either from the idea, then merge its branch or discard it.")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 700)
        .background(Theme.elevated)
        .preferredColorScheme(.dark)
        .environment(\.workspaceAccent, store.accent.color)
        .onAppear {
            store.ideaError = nil
            if preview == nil { store.refreshIdeas() }
            draftFocused = true
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(store.accent.color)
            VStack(alignment: .leading, spacing: 3) {
                Text("Ideas for “\(project.name)”").font(Theme.Font.title).lineLimit(1)
                Text(project.path)
                    .font(Theme.Font.mono)
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            IdeaEditor(text: $draft, focused: draftFocused, height: 56)
                .focused($draftFocused)
                .accessibilityLabel(Text("New idea for this project"))
            Button("Add Idea") {
                store.addIdea(draft, to: project)
                draft = ""
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || preview != nil)
            .help("Add the idea (⌘↩)")
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.ideasUnsupported && preview == nil {
            empty(title: "The session host is from an older version",
                  detail: "Restart it from Settings → General to use ideas.")
        } else if ideas.isEmpty {
            empty(title: "No ideas yet",
                  detail: "Write down what you would like done in this project, in a line or two. Also from the web page and with `tly idea add`.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(ideas) { idea in
                        IdeaRow(idea: idea, stage: store.stage(of: idea), isPreview: preview != nil) { dismiss() }
                        Divider().overlay(Theme.hairline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func empty(title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "lightbulb")
                .font(.system(size: 22))
                .foregroundStyle(Theme.tertiaryText)
            Text(title).font(Theme.Font.bodyMedium)
            Text(detail)
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.tertiaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The text field of an idea or of its brief.
private struct IdeaEditor: View {
    @Environment(\.workspaceAccent) private var accent
    @Binding var text: String
    var focused: Bool
    var height: CGFloat
    var mono = false

    var body: some View {
        TextEditor(text: $text)
            .font(mono ? Theme.Font.mono : Theme.Font.body)
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(focused ? accent.opacity(0.7) : Theme.hairline, lineWidth: 1))
    }
}

private struct IdeaRow: View {
    @Environment(AppStore.self) private var store
    let idea: Idea
    let stage: AppStore.IdeaStage
    let isPreview: Bool
    let close: () -> Void

    private enum Field: Hashable { case text, brief, say, answer(Int) }
    @State private var text = ""
    @State private var brief = ""
    @State private var say = ""
    @State private var answers: [String] = []
    @State private var wholeThread = false
    @FocusState private var focus: Field?

    private var busy: Bool { stage == .polishing || stage == .launching || stage == .merging }
    private var questions: [String] { idea.questions.map(Idea.splitQuestions) ?? [] }
    /// The model's questions show where they are answered, not twice.
    private var notes: [Idea.Note] {
        var all = idea.thread ?? []
        if idea.questions != nil, all.last?.who == .model { all.removeLast() }
        return wholeThread ? all : Array(all.suffix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(stage.label)
                    .font(Theme.Font.label)
                    .foregroundStyle(tint)
                if busy { ProgressView().controlSize(.small).scaleEffect(0.7) }
                if let branch = idea.branch {
                    Text(branch)
                        .font(Theme.Font.mono)
                        .foregroundStyle(Theme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                } else if let merged = idea.merged {
                    Text("Merged into \(merged)").font(Theme.Font.caption).foregroundStyle(Theme.tertiaryText)
                }
                Spacer()
                if let changes = idea.changes {
                    Text(store.changesLabel(changes))
                        .font(Theme.Font.caption)
                        .foregroundStyle(changes.uncommitted ? SessionStatus.needsInput.text : Theme.secondaryText)
                }
            }
            if stage == .done {
                Text(idea.title).font(Theme.Font.body).foregroundStyle(Theme.secondaryText).lineLimit(1)
            } else {
                IdeaEditor(text: $text, focused: focus == .text, height: height(of: text, lines: 2...6))
                    .focused($focus, equals: .text)
                    .disabled(busy)
                    .accessibilityLabel(Text("Idea"))
                if idea.brief != nil {
                    Text("Brief for the agent").font(Theme.Font.caption).foregroundStyle(Theme.tertiaryText)
                    IdeaEditor(text: $brief, focused: focus == .brief, height: height(of: brief, lines: 3...9), mono: true)
                        .focused($focus, equals: .brief)
                        .disabled(busy || idea.state == .launched)
                        .accessibilityLabel(Text("Brief for the agent"))
                }
                thread
                if !questions.isEmpty { asked }
            }
            if let error = idea.error {
                Text(error)
                    .font(Theme.Font.caption)
                    .foregroundStyle(SessionStatus.needsInput.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if stage != .done && questions.isEmpty { follow }
            buttons
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 12)
        .opacity(stage == .done ? 0.7 : 1)
        .onAppear { reset() }
        // Saved when the field is left; what the host sends back replaces it unless it is being written in.
        .onChange(of: focus) { old, _ in if old == .text || old == .brief { save() } }
        .onChange(of: idea) { _, _ in if focus != .text && focus != .brief { reset() } }
    }

    /// What was said about the idea since it was written: its author, the model's questions, the agent's reports.
    @ViewBuilder
    private var thread: some View {
        let count = (idea.thread ?? []).count
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if !wholeThread && count > notes.count + (idea.questions != nil ? 1 : 0) {
                    Button("Show Everything Said") { wholeThread = true }
                        .buttonStyle(.plain)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(who(note.who))
                            .font(Theme.Font.caption)
                            .foregroundStyle(note.who == .me ? Theme.tertiaryText : SessionStatus.working.text)
                            .frame(width: 52, alignment: .leading)
                        Text(note.text)
                            .font(Theme.Font.body)
                            .foregroundStyle(note.who == .me ? Theme.secondaryText : Theme.text)
                            .lineLimit(wholeThread ? nil : 8)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    /// The model's questions, each with its answer.
    private var asked: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("The model asks before writing the brief:")
                .font(Theme.Font.caption)
                .foregroundStyle(SessionStatus.needsInput.text)
            ForEach(Array(questions.enumerated()), id: \.offset) { i, question in
                Text(question)
                    .font(Theme.Font.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Your answer", text: answer(i), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Theme.Font.body)
                    .lineLimit(1...4)
                    .padding(7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline, lineWidth: 1))
                    .focused($focus, equals: .answer(i))
                    .disabled(busy)
            }
            Button("Answer") {
                guard let message = Idea.answers(to: questions, answers) else { return }
                act { store.sayToIdea(idea.id, message) }
                answers = []
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isPreview || busy || Idea.answers(to: questions, answers) == nil)
            .help("Send the answers to the model, which writes the brief")
        }
    }

    /// Where the idea goes on: to the model while there is only a brief, to its agent once launched.
    private var follow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(idea.state == .launched ? LocalizedStringKey("Tell its agent what is next…")
                                               : LocalizedStringKey("Tell the model what to change…"),
                      text: $say, axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.Font.body)
                .lineLimit(1...5)
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline, lineWidth: 1))
                .focused($focus, equals: .say)
                .onSubmit { send() }
            Button("Send") { send() }
                .buttonStyle(SecondaryButtonStyle(compact: true))
                .disabled(say.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help(idea.state == .launched ? LocalizedStringKey("Its agent goes on with its conversation, also if it had stopped")
                                               : LocalizedStringKey("The model writes the brief again with this taken in"))
        }
        .disabled(isPreview || busy)
    }

    @ViewBuilder
    private var buttons: some View {
        HStack(spacing: 6) {
            if idea.state == .new || idea.state == .ready {
                if idea.brief == nil {
                    Button("Polish") { act { store.polishIdea(idea.id) } }
                        // Answering is what comes next while the model waits for it.
                        .buttonStyle(questions.isEmpty ? AnyButtonStyle(PrimaryButtonStyle()) : AnyButtonStyle(SecondaryButtonStyle(compact: true)))
                        .help("A model reads the project and writes the brief")
                    Button("Launch") { act { store.launchIdea(idea.id) } }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                        .help("Start an agent on the idea as written, in its own branch and worktree")
                } else {
                    Button("Polish Again") { act { store.polishIdea(idea.id) } }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                        .help("The model writes the brief from the idea's text, from scratch")
                    Button("Launch") { act { store.launchIdea(idea.id) } }
                        .buttonStyle(PrimaryButtonStyle())
                        .help("Start an agent on the brief, in its own branch and worktree")
                }
            }
            if let session = store.session(idea.id) {
                Button("Show Session") {
                    store.show(idea.id)
                    close()
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
                if store.canShowChanges(session) {
                    Button("Show Changes…") {
                        close()
                        // One sheet at a time: this one has to be gone first.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.changesSessionID = idea.id }
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                }
            }
            if idea.state == .launched {
                if idea.branch != nil {
                    Button("Merge…") { store.confirmMergeIdea(idea) }
                        .buttonStyle(stage == .review ? AnyButtonStyle(PrimaryButtonStyle()) : AnyButtonStyle(SecondaryButtonStyle(compact: true)))
                        .disabled(stage != .review)
                        .help("Merge its branch into the project's and remove its worktree and session")
                }
                Button("Discard…") { store.confirmDiscardIdea(idea) }
                    .buttonStyle(SecondaryButtonStyle(compact: true, destructive: true))
                    .help("Delete its worktree, its branch and its session; the idea stays")
            }
            Spacer()
            if stage == .done {
                if idea.merged == nil { Button("Reopen") { set(.new) }.buttonStyle(SecondaryButtonStyle(compact: true)) }
            } else if !busy {
                Button("Done") { set(.done) }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .help("Settled some other way: it leaves the count")
            }
            Button("Delete…") { store.confirmRemoveIdea(idea) }
                .buttonStyle(SecondaryButtonStyle(compact: true, destructive: true))
        }
        .disabled(isPreview || busy)
    }

    private var tint: Color {
        switch stage {
        case .needsInput, .review: SessionStatus.needsInput.text
        case .running, .polishing, .launching, .merging: SessionStatus.working.text
        case .ready: SessionStatus.idle.text
        case .new, .done: Theme.secondaryText
        }
    }

    private func who(_ who: Idea.Note.Who) -> LocalizedStringKey {
        switch who {
        case .me: "You"
        case .model: "Model"
        case .agent: "Agent"
        }
    }

    private func answer(_ i: Int) -> Binding<String> {
        Binding(get: { i < answers.count ? answers[i] : "" },
                set: { new in
                    if answers.count <= i { answers += Array(repeating: "", count: i + 1 - answers.count) }
                    answers[i] = new
                })
    }

    private func send() {
        let message = say.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        act { store.sayToIdea(idea.id, message) }
        say = ""
    }

    private func height(of text: String, lines: ClosedRange<Int>) -> CGFloat {
        // Wrapped lines count too, roughly: the field is about 90 characters wide.
        let count = text.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + 1 + $1.count / 90 }
        return CGFloat(min(max(count, lines.lowerBound), lines.upperBound)) * 17 + 14
    }

    private func reset() {
        text = idea.text
        brief = idea.brief ?? ""
    }

    /// The fields first, so a button never acts on text the host has not seen.
    private func act(_ action: () -> Void) {
        save()
        action()
    }

    private func save() {
        guard !isPreview, !busy else { return }
        var edited = idea
        edited.text = text
        if idea.brief != nil { edited.brief = brief }
        let same = edited.text.trimmingCharacters(in: .whitespacesAndNewlines) == idea.text
            && (edited.brief ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == (idea.brief ?? "")
        if !same { store.editIdea(edited) }
    }

    private func set(_ state: Idea.State) {
        var edited = idea
        edited.text = text
        if idea.brief != nil { edited.brief = brief }
        edited.state = state
        store.editIdea(edited)
    }
}

/// Two button styles in one place: SwiftUI wants a single type.
private struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
