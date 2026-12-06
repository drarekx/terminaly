import AppKit
import Foundation
import TerminalyKit

/// Scheduled tasks. The session host keeps and runs them (`crons.json`); the app shows the list the
/// host sends and asks it for every change, like `tly cron` does.
extension AppStore {
    func crons(in project: Project) -> [CronJob] {
        crons.filter { $0.folder == project.path }.sorted { $0.createdAt < $1.createdAt }
    }

    func refreshCrons() {
        terminals.client.request(Message(type: "cronList"), timeout: TerminalRegistry.replyTimeout) { [weak self] reply in
            guard let self else { return }
            if let error = reply.error {
                // A host from before scheduled tasks keeps running after an update until it is restarted.
                self.cronsUnsupported = error.hasPrefix("unknown request")
                return
            }
            self.cronsUnsupported = false
            self.crons = reply.crons ?? []
        }
    }

    func setCron(_ id: UUID, enabled: Bool) {
        var m = Message(type: "cronSet", id: id)
        m.enabled = enabled
        cronRequest(m)
    }

    /// Starts its session now, whatever its schedule says; it does not change when it runs next.
    func runCron(_ id: UUID) {
        cronRequest(Message(type: "cronRun", id: id))
    }

    func removeCron(_ id: UUID) {
        cronRequest(Message(type: "cronRemove", id: id))
    }

    func confirmRemoveCron(_ job: CronJob) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Delete the scheduled task “\(job.title)”?")
        alert.informativeText = String(localized: "It will not run again. The session of its last run stays in the project.")
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        removeCron(job.id)
    }

    /// The list itself comes back in the host's `crons` event, to every client.
    private func cronRequest(_ m: Message) {
        terminals.client.request(m, timeout: TerminalRegistry.replyTimeout) { [weak self] reply in
            self?.cronError = reply.error
        }
    }
}

/// A schedule in words, for the shapes people ask for; anything else shows as its cron expression.
enum CronSummary {
    static func text(for job: CronJob) -> String {
        if let at = job.at {
            return String(localized: "Once, \(at.formatted(date: .abbreviated, time: .shortened))")
        }
        return text(for: job.schedule ?? "")
    }

    static func text(for schedule: String) -> String {
        let f = schedule.split(separator: " ").map(String.init)
        guard f.count == 5 else { return schedule }
        let (minute, hour, day, month, weekday) = (f[0], f[1], f[2], f[3], f[4])
        guard month == "*" else { return schedule }
        if hour == "*", day == "*", weekday == "*" {
            if minute == "*" { return String(localized: "Every minute") }
            if minute.hasPrefix("*/"), let n = Int(minute.dropFirst(2)) { return String(localized: "Every \(n) minutes") }
            if let m = Int(minute) { return String(localized: "Every hour at minute \(m)") }
            return schedule
        }
        if minute == "0", hour.hasPrefix("*/"), let n = Int(hour.dropFirst(2)), day == "*", weekday == "*" {
            return String(localized: "Every \(n) hours")
        }
        guard let m = Int(minute), let h = Int(hour), let time = clock(h, m) else { return schedule }
        if day == "*", weekday == "*" { return String(localized: "Every day at \(time)") }
        if day == "*", weekday == "1-5" { return String(localized: "Weekdays at \(time)") }
        if day == "*", weekday == "0,6" || weekday == "6,0" || weekday == "6,7" { return String(localized: "Weekends at \(time)") }
        if day == "*", let d = Int(weekday), (0...7).contains(d) {
            // Calendar's symbols start on Sunday, like cron's 0.
            let name = Calendar.current.standaloneWeekdaySymbols[d % 7]
            return String(localized: "Every \(name) at \(time)")
        }
        if weekday == "*", let d = Int(day) { return String(localized: "Day \(d) of every month at \(time)") }
        return schedule
    }

    private static func clock(_ hour: Int, _ minute: Int) -> String? {
        var c = DateComponents()
        c.hour = hour
        c.minute = minute
        return Calendar.current.date(from: c)?.formatted(date: .omitted, time: .shortened)
    }
}
