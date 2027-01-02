import SwiftUI

struct CommandPaletteView: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private struct Item: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let symbol: String
        var status: SessionStatus? = nil
        let action: () -> Void
    }

    private var items: [Item] {
        var all: [Item] = []
        for ws in store.workspaces where ws.id != store.selectedWorkspaceID {
            all.append(Item(id: "w\(ws.id)", title: String(localized: "Go to \(ws.name)"), subtitle: String(localized: "Workspace"),
                            symbol: ws.symbol) { store.selectWorkspace(ws.id) })
        }
        if store.hasSessionNeedingInput {
            all.append(Item(id: "next-attention", title: String(localized: "Next Session Needing Input"), subtitle: String(localized: "Session"),
                            symbol: "bell.badge") { store.focusNextAttention() })
        }
        all.append(Item(id: "broadcast", title: String(localized: "Send to Sessions…"), subtitle: String(localized: "Session"),
                        symbol: "paperplane") { BroadcastState.shared.isPresented = true })
        for s in store.sessions where !s.archived {
            let project = store.project(s.projectID)?.name ?? ""
            let ws = store.workspace(of: s.id).map { "\($0.name) › " } ?? ""
            all.append(Item(id: "s\(s.id)", title: s.title, subtitle: "\(ws)\(project)",
                            symbol: s.symbol, status: s.status) { store.show(s.id) })
        }
        all.append(Item(id: "home-shell", title: String(localized: "Terminal in Home Folder"), subtitle: "~",
                        symbol: "terminal") { store.newHomeShell() })
        for p in store.visibleProjects {
            for preset in store.presets {
                all.append(Item(id: "n\(p.id)\(preset.id)", title: String(localized: "New \(preset.label)"), subtitle: p.name,
                                symbol: "plus") { store.newSession(preset: preset, in: p) })
            }
            all.append(Item(id: "ideas\(p.id)", title: String(localized: "Ideas…"), subtitle: p.name,
                            symbol: "lightbulb") { store.ideasProjectID = p.id })
            all.append(Item(id: "crons\(p.id)", title: String(localized: "Scheduled Tasks…"), subtitle: p.name,
                            symbol: "clock.arrow.circlepath") { store.cronsProjectID = p.id })
            if store.sandboxesAvailable {
                all.append(Item(id: "sbx-claude\(p.id)", title: String(localized: "New Claude in a Sandbox"), subtitle: p.name,
                                symbol: "shippingbox") { store.newSandboxSession(agent: "claude", in: p) })
                all.append(Item(id: "sbx-codex\(p.id)", title: String(localized: "New Codex in a Sandbox"), subtitle: p.name,
                                symbol: "shippingbox") { store.newSandboxSession(agent: "codex", in: p) })
                all.append(Item(id: "sbx-list\(p.id)", title: String(localized: "Sandboxes…"), subtitle: p.name,
                                symbol: "shippingbox") { store.sandboxesProjectID = p.id })
            }
        }
        if store.canRestoreLayoutBeforeSwarm {
            all.append(Item(id: "swarm-back", title: String(localized: "Back to Layout"), subtitle: String(localized: "Pane"),
                            symbol: "arrow.uturn.backward") { store.restoreLayoutBeforeSwarm() })
        }
        all.append(Item(id: "split-h", title: String(localized: "Split Right"), subtitle: String(localized: "Pane"), symbol: "rectangle.split.2x1") { store.split(.horizontal) })
        all.append(Item(id: "split-v", title: String(localized: "Split Down"), subtitle: String(localized: "Pane"), symbol: "rectangle.split.1x2") { store.split(.vertical) })
        all.append(Item(id: "new-ws", title: String(localized: "New Workspace"), subtitle: String(localized: "Workspace"), symbol: "plus.rectangle.on.rectangle") { store.addWorkspace() })
        all.append(Item(id: "add", title: String(localized: "Add Project…"), subtitle: String(localized: "Project"), symbol: "folder.badge.plus") { store.addProjectWithPanel() })
        all.append(Item(id: "new-project", title: String(localized: "New Project…"), subtitle: String(localized: "Project"), symbol: "folder.fill.badge.plus") { store.newProjectWithPanel() })
        for s in store.archivedSessions {
            all.append(Item(id: "a\(s.id)", title: String(localized: "Restore \(s.title)"), subtitle: String(localized: "Archived"),
                            symbol: "archivebox") { store.show(s.id) })
        }

        let q = query.lowercased().split(separator: " ")
        guard !q.isEmpty else { return all }
        return all.filter { item in
            let hay = (item.title + " " + item.subtitle).lowercased()
            return q.allSatisfy { hay.contains($0) }
        }
    }

    var body: some View {
        let results = items
        ZStack(alignment: .top) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { close() }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.6))
                    TextField("Search sessions, presets, actions…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .focused($focused)
                        .onSubmit { run(results) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                Rectangle().fill(Theme.hairline).frame(height: 1)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { i, item in
                                HStack(spacing: 10) {
                                    if let status = item.status {
                                        Circle().fill(status.dot).frame(width: 8, height: 8).frame(width: 18)
                                    } else {
                                        Image(systemName: item.symbol)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Theme.text.opacity(0.6))
                                            .frame(width: 18)
                                    }
                                    Text(item.title)
                                        .font(i == index ? Theme.Font.bodyStrong : Theme.Font.body)
                                    Spacer()
                                    Text(item.subtitle)
                                        .font(Theme.Font.caption)
                                        .foregroundStyle(Theme.secondaryText)
                                }
                                .padding(.horizontal, 10)
                                .frame(minHeight: 36)
                                .background(RoundedRectangle(cornerRadius: 8)
                                    .fill(i == index ? store.accent.color.opacity(0.22) : .clear))
                                .contentShape(Rectangle())
                                .onTapGesture { index = i; run(results) }
                                .id(i)
                            }
                        }
                    }
                    .padding(6)
                    .frame(maxHeight: 340)
                    .onChange(of: index) { _, i in proxy.scrollTo(i) }
                }
            }
            .frame(width: 580)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.elevated))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 30, y: 18)
            .padding(.top, 80)
        }
        .onAppear { focused = true }
        .onChange(of: query) { _, _ in index = 0 }
        .onKeyPress(.downArrow) { index = min(index + 1, max(results.count - 1, 0)); return .handled }
        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
        .onKeyPress(.escape) { close(); return .handled }
    }

    private func run(_ results: [Item]) {
        guard results.indices.contains(index) else { return }
        let action = results[index].action
        close()
        action()
    }

    private func close() {
        store.showPalette = false
        if let id = store.selectedSessionID { store.terminals.focus(id) }
    }
}
