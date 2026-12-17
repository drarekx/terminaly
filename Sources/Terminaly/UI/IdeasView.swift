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
                .frame(height: 380)
            if let error = store.ideaError {
                Text(error)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.removed)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text("Polish has a model turn the idea into a brief you can edit. Launch starts an agent on it in its own branch and worktree: it commits there and stops, and you review it.")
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
        .frame(width: 660)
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

    private enum Field { case text, brief }
    @State private var text = ""
    @State private var brief = ""
    @FocusState private var focus: Field?

    private var busy: Bool { stage == .polishing || stage == .launching }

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
                }
                Spacer()
            }
            if stage == .done {
                Text(idea.title).font(Theme.Font.body).foregroundStyle(Theme.secondaryText).lineLimit(1)
            } else {
                IdeaEditor(text: $text, focused: focus == .text, height: height(of: text, lines: 2...6))
                    .focused($focus, equals: .text)
                    .disabled(busy)
                    .accessibilityLabel(Text("Idea"))
                if let questions = idea.questions {
                    Text("The model asks. Answer in the idea's text and polish again:")
                        .font(Theme.Font.caption)
                        .foregroundStyle(SessionStatus.needsInput.text)
                    Text(questions)
                        .font(Theme.Font.body)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if idea.brief != nil {
                    Text("Brief for the agent").font(Theme.Font.caption).foregroundStyle(Theme.tertiaryText)
                    IdeaEditor(text: $brief, focused: focus == .brief, height: height(of: brief, lines: 3...9), mono: true)
                        .focused($focus, equals: .brief)
                        .disabled(busy)
                        .accessibilityLabel(Text("Brief for the agent"))
                }
            }
            if let error = idea.error {
                Text(error)
                    .font(Theme.Font.caption)
                    .foregroundStyle(SessionStatus.needsInput.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 12)
        .opacity(stage == .done ? 0.7 : 1)
        .onAppear { reset() }
        // Saved when the field is left; what the host sends back replaces it unless it is being written in.
        .onChange(of: focus) { old, _ in if old != nil { save() } }
        .onChange(of: idea) { _, _ in if focus == nil { reset() } }
    }

    @ViewBuilder
    private var buttons: some View {
        HStack(spacing: 6) {
            if idea.state == .new || idea.state == .ready {
                if idea.brief == nil {
                    Button("Polish") { act { store.polishIdea(idea.id) } }
                        .buttonStyle(PrimaryButtonStyle())
                        .help("A model reads the project and writes the brief")
                    Button("Launch") { act { store.launchIdea(idea.id) } }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                        .help("Start an agent on the idea as written, in its own branch and worktree")
                } else {
                    Button("Polish Again") { act { store.polishIdea(idea.id) } }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                    Button("Launch") { act { store.launchIdea(idea.id) } }
                        .buttonStyle(PrimaryButtonStyle())
                        .help("Start an agent on the brief, in its own branch and worktree")
                }
            }
            if store.session(idea.id) != nil {
                Button("Show Session") {
                    store.show(idea.id)
                    close()
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
            }
            Spacer()
            if stage == .done {
                Button("Reopen") { set(.new) }.buttonStyle(SecondaryButtonStyle(compact: true))
            } else if !busy {
                Button("Done") { set(.done) }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .help("Merged or dropped: it leaves the count")
            }
            Button("Delete…") { store.confirmRemoveIdea(idea) }
                .buttonStyle(SecondaryButtonStyle(compact: true, destructive: true))
        }
        .disabled(isPreview || busy)
    }

    private var tint: Color {
        switch stage {
        case .needsInput, .review: SessionStatus.needsInput.text
        case .running, .polishing, .launching: SessionStatus.working.text
        case .ready: SessionStatus.idle.text
        case .new, .done: Theme.secondaryText
        }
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
