import AppKit
import SwiftUI

/// The help window: topics on the left, the page on the right. Its own window, so it can stay
/// open next to the terminals while trying what it explains.
struct HelpView: View {
    static let windowID = "help"

    @Environment(AppStore.self) private var store
    /// Snapshot mode opens a given topic.
    var initialTopic: String? = nil
    @State private var selected = HelpContent.topics.first?.id ?? ""
    @State private var query = ""

    private var topics: [HelpTopic] { HelpContent.search(query, in: HelpContent.topics) }
    private var topic: HelpTopic? { topics.first { $0.id == selected } ?? topics.first }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().overlay(Theme.hairline)
            page
        }
        .frame(minWidth: 720, idealWidth: 860, minHeight: 460, idealHeight: 620)
        .background(Theme.ground)
        .preferredColorScheme(.dark)
        .environment(\.workspaceAccent, store.accent.color)
        .onAppear { if let initialTopic { selected = initialTopic } }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.tertiaryText)
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
                    .font(Theme.Font.body)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(topics) { t in
                        HelpTopicRow(topic: t, selected: t.id == topic?.id) { selected = t.id }
                    }
                    if topics.isEmpty {
                        Text("No results")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.tertiaryText)
                            .padding(8)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 230)
        .background(Theme.sidebar(store.accent))
    }

    private var page: some View {
        ScrollView {
            if let topic {
                VStack(alignment: .leading, spacing: 12) {
                    Text(topic.title)
                        .font(Theme.Font.title)
                        .foregroundStyle(Theme.text)
                        .padding(.bottom, 2)
                    ForEach(Array(topic.blocks.enumerated()), id: \.offset) { _, block in
                        HelpBlockView(block: block)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
        }
        // A new page starts at its top.
        .id(topic?.id)
        .background(Theme.ground)
    }
}

private struct HelpTopicRow: View {
    @Environment(\.workspaceAccent) private var accent
    let topic: HelpTopic
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Hover { hovering in
                HStack(spacing: 8) {
                    Image(systemName: topic.icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selected ? accent : Theme.secondaryText)
                        .frame(width: 18)
                    Text(topic.title)
                        .font(selected ? Theme.Font.bodyStrong : Theme.Font.body)
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 30)
                .background(RoundedRectangle(cornerRadius: 7)
                    .fill(Color.white.opacity(selected ? 0.10 : hovering ? 0.05 : 0)))
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct HelpBlockView: View {
    let block: HelpBlock

    var body: some View {
        switch block {
        case .heading(let s):
            Text(s)
                .font(Theme.Font.bodyStrong)
                .foregroundStyle(Theme.text)
                .padding(.top, 8)
        case .text(let s):
            prose(s)
        case .bullets(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(Theme.tertiaryText)
                        prose(item)
                    }
                }
            }
        case .keys(let rows):
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 7) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        Text(row.first ?? "")
                            .font(Theme.Font.mono)
                            .foregroundStyle(Theme.text)
                            .fixedSize()
                        prose(row.dropFirst().joined(separator: " "))
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pane))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline))
        case .code(let s):
            HelpCodeBlock(code: s)
        case .note(let s):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "info.circle").foregroundStyle(Theme.secondaryText)
                prose(s)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
        }
    }

    private func prose(_ markdown: String) -> some View {
        Text(HelpBlockView.inline(markdown))
            .font(Theme.Font.body)
            .foregroundStyle(Theme.secondaryText)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Inline Markdown only (`**bold**`, `` `code` ``); bold reads as primary text.
    static func inline(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var text = try? AttributedString(markdown: markdown, options: options) else { return AttributedString(markdown) }
        for run in text.runs {
            guard let intent = run.inlinePresentationIntent else { continue }
            if intent.contains(.stronglyEmphasized) { text[run.range].foregroundColor = Theme.text }
            if intent.contains(.code) {
                text[run.range].font = Theme.Font.mono
                text[run.range].foregroundColor = Theme.text
            }
        }
        return text
    }
}

private struct HelpCodeBlock: View {
    let code: String
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // Wrapped, not scrolled: a prompt cut at the edge reads as if it ended there.
            Text(code)
                .font(Theme.Font.mono)
                .foregroundStyle(Theme.text)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(IconButtonStyle(size: 26))
            .help(copied ? LocalizedStringKey("Copied") : LocalizedStringKey("Copy"))
            .accessibilityLabel("Copy")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.pane))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline))
    }
}
