import AppKit
import SwiftUI
import TerminalyKit

/// "Sandboxes…" of a project: the Docker sandboxes working on its folder or on its sessions' worktrees,
/// with the session that shows each one. A sandbox outlives its session, so this is where they are
/// reopened, stopped or deleted.
struct SandboxesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let project: Project
    /// Snapshot mode passes made-up sandboxes instead of running sbx.
    var preview: [AppStore.ProjectSandbox]? = nil
    @State private var boxes: [AppStore.ProjectSandbox]?
    @State private var error: String?
    @State private var loading = false
    /// Sandbox being stopped or deleted.
    @State private var busy: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider().overlay(Theme.hairline)
            content
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 300)
            if let error {
                Text(error)
                    .font(Theme.Font.mono)
                    .foregroundStyle(Theme.removed)
                    .textSelection(.enabled)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text("Each sandbox is a virtual machine whose workspace is the folder. It stays when its session stops.")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 600)
        .background(Theme.elevated)
        .preferredColorScheme(.dark)
        .environment(\.workspaceAccent, store.accent.color)
        .onAppear {
            if let preview { boxes = preview } else { load() }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "shippingbox")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(store.accent.color)
            VStack(alignment: .leading, spacing: 3) {
                Text("Sandboxes of “\(project.name)”").font(Theme.Font.title).lineLimit(1)
                Text(project.path)
                    .font(Theme.Font.mono)
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button(action: load) { Image(systemName: "arrow.clockwise") }
                .buttonStyle(IconButtonStyle(size: 28))
                .help("Refresh")
                .accessibilityLabel("Refresh")
                .disabled(loading || preview != nil)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let boxes {
            if boxes.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.tertiaryText)
                    Text("No sandboxes").font(Theme.Font.bodyMedium)
                    Text("Start one from the project's + menu: Claude or Codex in a Sandbox.")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.tertiaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(boxes) { box in row(box) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else if error == nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Asking sbx…").font(Theme.Font.body).foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(_ box: AppStore.ProjectSandbox) -> some View {
        let running = box.info.status?.lowercased() == "running"
        let session = store.session(box.sessionID)
        return HStack(spacing: 10) {
            Circle()
                .fill(running ? SessionStatus.idle.dot : SessionStatus.exited.dot)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(box.info.name).font(Theme.Font.mono.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                Text(details(box, session: session))
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            if busy == box.info.name {
                ProgressView().controlSize(.small)
            }
            Button("Open") {
                store.openSandbox(box, in: project)
                dismiss()
            }
            .buttonStyle(SecondaryButtonStyle(compact: true))
            .help(session == nil ? Text("Opens it in a new session") : Text("Shows its session, started if it is stopped"))
            Button("Stop") { stop(box) }
                .buttonStyle(SecondaryButtonStyle(compact: true))
                .disabled(!running || busy != nil || preview != nil)
            Button("Delete…") { delete(box) }
                .buttonStyle(SecondaryButtonStyle(compact: true, destructive: true))
                .disabled(busy != nil || preview != nil)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    /// "Running · claude · session “Claude 2” · worktree feat-x"
    private func details(_ box: AppStore.ProjectSandbox, session: Session?) -> String {
        var parts = [box.info.status.map(statusName) ?? String(localized: "Unknown")]
        if let agent = box.info.agent { parts.append(agent) }
        if let session {
            parts.append(String(localized: "session “\(session.title)”"))
        } else {
            parts.append(String(localized: "no session"))
        }
        if box.folder != project.path { parts.append(URL(fileURLWithPath: box.folder).lastPathComponent) }
        return parts.joined(separator: " · ")
    }

    private func statusName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "running": String(localized: "Running")
        case "stopped": String(localized: "Stopped")
        default: raw
        }
    }

    private func load() {
        guard preview == nil else { return }
        loading = true
        let query = store.sandboxQuery(for: project)
        Task.detached {
            let result = Result { try AppStore.projectSandboxes(query) }
            await MainActor.run {
                loading = false
                switch result {
                case .success(let found): boxes = found; error = nil
                case .failure(let failure): error = failure.localizedDescription
                }
            }
        }
    }

    private func stop(_ box: AppStore.ProjectSandbox) {
        busy = box.info.name
        let name = box.info.name
        Task.detached {
            let failure: String?
            do { try Sandbox.stop(name); failure = nil } catch { failure = error.localizedDescription }
            await MainActor.run {
                busy = nil
                error = failure
                load()
            }
        }
    }

    private func delete(_ box: AppStore.ProjectSandbox) {
        store.confirmDeleteSandbox(box) { failure in
            busy = nil
            error = failure?.localizedDescription
            load()
        }
    }
}
