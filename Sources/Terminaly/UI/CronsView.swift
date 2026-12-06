import AppKit
import SwiftUI
import TerminalyKit

/// "Scheduled Tasks…" of a project: what runs in it on its own, why, and when. Agents create the tasks
/// (`tly cron add`, when asked to do something at a given time); here they are read, turned on or off,
/// run now and deleted.
struct CronsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let project: Project
    /// Snapshot mode passes made-up tasks instead of asking the host.
    var preview: [CronJob]? = nil

    private var jobs: [CronJob] { preview ?? store.crons(in: project) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider().overlay(Theme.hairline)
            content
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 400)
            if let error = store.cronError {
                Text(error)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.removed)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text("Each run starts the task's session in the project, with a clean conversation, and stops it when it is done. Tasks run while the session host is up, also with Terminaly closed.")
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
        .frame(width: 640)
        .background(Theme.elevated)
        .preferredColorScheme(.dark)
        .environment(\.workspaceAccent, store.accent.color)
        .onAppear {
            store.cronError = nil
            if preview == nil { store.refreshCrons() }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(store.accent.color)
            VStack(alignment: .leading, spacing: 3) {
                Text("Scheduled tasks of “\(project.name)”").font(Theme.Font.title).lineLimit(1)
                Text(project.path)
                    .font(Theme.Font.mono)
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.cronsUnsupported && preview == nil {
            empty(title: "The session host is from an older version",
                  detail: "Restart it from Settings → General to use scheduled tasks.")
        } else if jobs.isEmpty {
            empty(title: "No scheduled tasks",
                  detail: "Ask an agent in this project to do something at a given time, or every so often. It creates the task with `tly cron add`.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(jobs) { job in
                        row(job)
                        Divider().overlay(Theme.hairline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func empty(title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "clock.arrow.circlepath")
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

    private func row(_ job: CronJob) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Toggle("", isOn: Binding(get: { job.enabled }, set: { if preview == nil { store.setCron(job.id, enabled: $0) } }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .tint(store.accent.color)
                .help(job.enabled ? Text("On: it runs at its time") : Text("Off: it does not run"))
                .accessibilityLabel(Text("Run “\(job.title)” on schedule"))
            VStack(alignment: .leading, spacing: 4) {
                Text(job.title)
                    .font(Theme.Font.bodyStrong)
                    .foregroundStyle(job.enabled ? Theme.text : Theme.secondaryText)
                    .lineLimit(1)
                if !job.purpose.isEmpty {
                    Text(job.purpose)
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(timing(job))
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(job.prompt.map { "\(job.command) “\($0)”" } ?? job.command)
                    .font(Theme.Font.mono)
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
                    .help(job.prompt ?? job.command)
                if let error = job.lastError {
                    Text("Last run: \(error)")
                        .font(Theme.Font.caption)
                        .foregroundStyle(SessionStatus.needsInput.text)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                Button("Run Now") { store.runCron(job.id) }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                    .help("Starts its session now; its schedule stays as it is")
                if store.session(job.id) != nil {
                    Button("Show Session") {
                        store.show(job.id)
                        dismiss()
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                }
                Button("Delete…") { store.confirmRemoveCron(job) }
                    .buttonStyle(SecondaryButtonStyle(compact: true, destructive: true))
            }
            .disabled(preview != nil)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 12)
    }

    /// "Weekdays at 9:00 · 0 9 * * 1-5 · next 7 Dec 2026, 9:00 · last run … · 12 runs"
    private func timing(_ job: CronJob) -> String {
        var parts = [CronSummary.text(for: job)]
        if let schedule = job.schedule, parts[0] != schedule { parts.append(schedule) }
        if let next = job.nextRun, job.enabled {
            parts.append(String(localized: "next \(next.formatted(date: .abbreviated, time: .shortened))"))
        }
        if let last = job.lastRun {
            parts.append(String(localized: "last run \(last.formatted(date: .abbreviated, time: .shortened))"))
        }
        if job.runs > 0 { parts.append(String(localized: "runs: \(job.runs)")) }
        return parts.joined(separator: " · ")
    }
}
