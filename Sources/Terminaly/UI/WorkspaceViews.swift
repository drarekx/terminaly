import SwiftUI

/// Big workspace name at the top of its sidebar page. Double-click to rename.
struct WorkspaceTitle: View {
    @Environment(AppStore.self) private var store
    let workspace: Workspace
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var renaming: Bool { store.renamingWorkspaceID == workspace.id }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: workspace.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(workspace.color.color))
            if renaming {
                TextField("Workspace name", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17, weight: .bold))
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand { store.renamingWorkspaceID = nil }
                    .onAppear {
                        draft = workspace.name
                        focused = true
                    }
                    .onChange(of: focused) { _, f in if !f { commit() } }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(workspace.name)
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1)
                    Text(summary)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                .onTapGesture(count: 2) { store.renamingWorkspaceID = workspace.id }
            }
            Spacer(minLength: 4)
            PopoverMenuButton(width: 260) {
                Image(systemName: "ellipsis")
            } content: {
                WorkspacePopover(workspace: workspace)
            }
            .buttonStyle(IconButtonStyle(size: 30, filled: true))
            .help("Workspace options")
        }
        .frame(height: 36)
        .contextMenu { WorkspaceMenu(workspace: workspace) }
    }

    private var summary: String {
        let projects = store.projects(in: workspace)
        let ids = Set(projects.map(\.id))
        let sessions = store.sessions.filter { ids.contains($0.projectID) && !$0.archived }.count
        let p = projects.count == 1 ? String(localized: "1 project") : String(localized: "\(projects.count) projects")
        let s = sessions == 1 ? String(localized: "1 session") : String(localized: "\(sessions) sessions")
        return "\(p) · \(s)"
    }

    private func commit() {
        guard renaming else { return }
        store.renameWorkspace(workspace.id, to: draft)
        store.renamingWorkspaceID = nil
    }
}

/// Bottom of the sidebar: resource usage line, then add project · workspace icon dots · new workspace · settings.
struct SidebarFooter: View {
    @Environment(AppStore.self) var store
    @Namespace var selection
    @Environment(\.openWindow) var openWindow

    var body: some View {
        VStack(spacing: 2) {
            ResourcesButton()
            buttons
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(Theme.sidebar(store.accent).overlay(Color.black.opacity(0.18)))
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            PopoverMenuButton(width: 280) {
                Image(systemName: "folder.badge.plus")
            } content: {
                HomeShellRow()
                MenuDivider()
                MenuRow(title: "Add Project…", icon: "folder.badge.plus", shortcut: "⌘O") { store.addProjectWithPanel() }
                MenuRow(title: "New Project…", icon: "folder.fill.badge.plus", shortcut: "⇧⌘O") { store.newProjectWithPanel() }
            }
            .buttonStyle(IconButtonStyle())
            .help("New terminal or project")
            .accessibilityLabel("New terminal or project")

            // Centered when the dots fit, scrollable when there are too many.
            ViewThatFits(in: .horizontal) {
                dots.frame(maxWidth: .infinity)
                ScrollView(.horizontal) { dots }
                    .scrollIndicators(.never)
            }
            .frame(maxWidth: .infinity)

            Button { withAnimation(.smooth) { _ = store.addWorkspace() } } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(IconButtonStyle())
            .help("New Workspace (⇧⌘N)")
            .accessibilityLabel("New Workspace")
            Button { openWindow(id: HelpView.windowID) } label: {
                Image(systemName: "questionmark.circle")
            }
            .buttonStyle(IconButtonStyle())
            .help("Help (⌘?)")
            .accessibilityLabel("Help")
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(IconButtonStyle())
                .help("Settings (⌘,)")
                .accessibilityLabel("Settings")
        }
    }
}

/// A shell in no project, for the menus that start things.
struct HomeShellRow: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        MenuRow(title: "Terminal in Home Folder", icon: "terminal",
                subtitle: String(localized: "~ · in no project"), shortcut: "⇧⌘T") { store.newHomeShell() }
    }
}

extension SidebarFooter {
    var dots: some View {
        HStack(spacing: 2) {
            ForEach(store.workspaces) { ws in
                WorkspaceDot(workspace: ws, namespace: selection)
            }
        }
        .padding(.horizontal, 2)
        .frame(minHeight: 36)
    }
}

/// One workspace in the footer: its icon in a circle. The selected one grows and fills with
/// its color; the highlight slides between dots.
private struct WorkspaceDot: View {
    @Environment(AppStore.self) private var store
    let workspace: Workspace
    let namespace: Namespace.ID
    @State private var hovering = false
    @State private var dropTarget = false

    private var selected: Bool { store.selectedWorkspaceID == workspace.id }
    private var attention: Int { store.attentionCount(in: workspace) }

    var body: some View {
        ZStack {
            if selected {
                Circle()
                    .fill(workspace.color.color)
                    .matchedGeometryEffect(id: "selected", in: namespace)
                    .background(Circle().fill(Theme.ring(workspace.color)).padding(-3))
            } else {
                Circle().fill(workspace.color.color.opacity(hovering || dropTarget ? 0.32 : 0.20))
            }
            Image(systemName: workspace.symbol)
                .font(.system(size: selected ? 12 : 10, weight: .semibold))
                .foregroundStyle(selected ? Color.white : workspace.color.color)
        }
        .frame(width: selected ? 32 : 24, height: selected ? 32 : 24)
        .overlay(alignment: .topTrailing) {
            if attention > 0 {
                Circle().fill(.orange)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(Theme.sidebar(store.accent), lineWidth: 2))
                    .offset(x: 1, y: -1)
            }
        }
        .overlay { if dropTarget { Circle().strokeBorder(workspace.color.color, lineWidth: 2).padding(-3) } }
        .scaleEffect(hovering && !selected ? 1.12 : 1)
        .frame(width: 36, height: 36)
        .contentShape(Circle())
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: selected)
        .animation(.snappy(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) {
            store.selectWorkspace(workspace.id)
            store.renamingWorkspaceID = workspace.id
        }
        .onTapGesture {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) { store.selectWorkspace(workspace.id) }
        }
        .dropDestination(for: String.self) { items, _ in
            let ids = items.compactMap { $0.hasPrefix("project:") ? UUID(uuidString: String($0.dropFirst(8))) : nil }
            for id in ids { store.moveProject(id, to: workspace.id) }
            return !ids.isEmpty
        } isTargeted: { dropTarget = $0 }
        .help(attention > 0 ? String(localized: "\(workspace.name) — \(attention) need input") : workspace.name)
        .contextMenu { WorkspaceMenu(workspace: workspace) }
    }
}

/// Spacious workspace menu for the title's "…" button.
private struct WorkspacePopover: View {
    @Environment(AppStore.self) private var store
    let workspace: Workspace

    var body: some View {
        MenuRow(title: "Rename…", icon: "pencil") {
            store.selectWorkspace(workspace.id)
            store.renamingWorkspaceID = workspace.id
        }
        MenuDivider()
        MenuSectionLabel(title: "Icon")
        SymbolGrid(symbols: Workspace.symbols, selected: workspace.symbol) {
            store.setWorkspaceStyle(workspace.id, symbol: $0)
        }
        MenuSectionLabel(title: "Color")
        ColorSwatchRow(selected: workspace.color) { c in
            withAnimation(.smooth) { store.setWorkspaceStyle(workspace.id, color: c) }
        }
        MenuDivider()
        MenuRow(title: "Move Left", icon: "arrow.left") {
            withAnimation(.smooth) { store.moveWorkspace(workspace.id, by: -1) }
        }
        .disabled(store.workspaces.first?.id == workspace.id)
        MenuRow(title: "Move Right", icon: "arrow.right") {
            withAnimation(.smooth) { store.moveWorkspace(workspace.id, by: 1) }
        }
        .disabled(store.workspaces.last?.id == workspace.id)
        MenuRow(title: "New Workspace", icon: "plus.rectangle.on.rectangle", shortcut: "⇧⌘N") {
            withAnimation(.smooth) { _ = store.addWorkspace() }
        }
        MenuDivider()
        MenuRow(title: "Delete Workspace", icon: "trash", destructive: true) {
            WorkspaceMenu.confirmDelete(workspace, store: store)
        }
        .disabled(store.workspaces.count <= 1)
    }
}

/// Shared workspace actions (title menu, dot context menu).
struct WorkspaceMenu: View {
    @Environment(AppStore.self) private var store
    let workspace: Workspace

    var body: some View {
        Button("Rename…") {
            store.selectWorkspace(workspace.id)
            store.renamingWorkspaceID = workspace.id
        }
        Menu("Icon") {
            ForEach(Workspace.symbols, id: \.self) { symbol in
                Button { store.setWorkspaceStyle(workspace.id, symbol: symbol) } label: {
                    Label(symbol, systemImage: symbol)
                }
            }
        }
        Menu("Color") {
            ForEach(FolderColor.allCases, id: \.self) { c in
                Button(c.displayName) {
                    withAnimation(.smooth) { store.setWorkspaceStyle(workspace.id, color: c) }
                }
            }
        }
        Divider()
        Button("Move Left") { withAnimation(.smooth) { store.moveWorkspace(workspace.id, by: -1) } }
            .disabled(store.workspaces.first?.id == workspace.id)
        Button("Move Right") { withAnimation(.smooth) { store.moveWorkspace(workspace.id, by: 1) } }
            .disabled(store.workspaces.last?.id == workspace.id)
        Divider()
        Button("New Workspace") { withAnimation(.smooth) { _ = store.addWorkspace() } }
        Button("Delete Workspace", role: .destructive) { Self.confirmDelete(workspace, store: store) }
            .disabled(store.workspaces.count <= 1)
    }

    static func confirmDelete(_ workspace: Workspace, store: AppStore) {
        let count = store.projects(in: workspace).count
        guard count > 0 else { return withAnimation(.smooth) { store.deleteWorkspace(workspace.id) } }
        let alert = NSAlert()
        alert.messageText = String(localized: "Delete “\(workspace.name)”?")
        alert.informativeText = String(localized: "Its projects (\(count)) will move to another workspace. Sessions keep running.")
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { withAnimation(.smooth) { store.deleteWorkspace(workspace.id) } }
    }
}
