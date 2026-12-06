import Foundation
import TerminalyKit

/// The scheduled tasks and the timer that runs them. Everything on the daemon queue.
final class CronScheduler {
    private(set) var jobs: [CronJob] = []
    private let queue: DispatchQueue
    private var timer: DispatchSourceTimer?
    /// Starts the task's session. It reports back through `finished`.
    var start: ((CronJob) -> Void)?
    var onChange: (() -> Void)?

    static var url: URL { TerminalyPaths.stateDir.appendingPathComponent("crons.json") }

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    var hasEnabled: Bool { jobs.contains { $0.nextRun != nil } }

    func load() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: Self.url), let saved = try? dec.decode([CronJob].self, from: data) { jobs = saved }
        // Counted from now: what a recurring task missed while the host was not running is not made up for.
        // A one-off whose time passed still runs, right away.
        let now = Date()
        for i in jobs.indices { jobs[i].nextRun = jobs[i].next(after: now) }
        arm()
    }

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(jobs) else { return }
        try? data.write(to: Self.url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.url.path)
    }

    private func changed() {
        save()
        arm()
        onChange?()
    }

    func add(_ new: CronJob) -> Result<CronJob, CronError> {
        var job = new
        if let problem = job.problem { return .failure(CronError(problem)) }
        if jobs.count >= CronJob.maxJobs { return .failure(CronError("too many scheduled tasks (\(CronJob.maxJobs))")) }
        if jobs.contains(where: { $0.id == job.id }) { job.id = UUID() }
        job.runs = 0
        job.lastRun = nil
        job.lastError = nil
        job.nextRun = job.next(after: Date())
        jobs.append(job)
        changed()
        return .success(job)
    }

    /// nil, or why not.
    func setEnabled(_ id: UUID, _ enabled: Bool) -> String? {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return "no such scheduled task" }
        if enabled, let at = jobs[i].at, jobs[i].lastRun != nil || at < Date() {
            // Turning it on would run it at once, which is what "run now" is for.
            return "its time has passed: run it now, or schedule a new one"
        }
        jobs[i].enabled = enabled
        jobs[i].nextRun = jobs[i].next(after: Date())
        changed()
        return nil
    }

    func remove(_ id: UUID) -> Bool {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return false }
        jobs.remove(at: i)
        changed()
        return true
    }

    func runNow(_ id: UUID) -> Bool {
        guard let job = jobs.first(where: { $0.id == id }) else { return false }
        start?(job)
        return true
    }

    /// A run started (`error` nil) or could not.
    func finished(_ id: UUID, error: String?) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].lastRun = Date()
        jobs[i].lastError = error
        if error == nil { jobs[i].runs += 1 }
        save()
        onChange?()
    }

    /// The run's command ended on its own with a failure.
    func failed(_ id: UUID, error: String) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].lastError = error
        save()
        onChange?()
    }

    private func arm() {
        timer?.cancel()
        timer = nil
        guard let earliest = jobs.compactMap(\.nextRun).min() else { return }
        // Wall clock, so a Mac that slept wakes to what came due. Checked at least hourly: the clock may change.
        let wait = min(max(earliest.timeIntervalSinceNow, 0), 3600)
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(wallDeadline: .now() + wait)
        t.setEventHandler { [weak self] in self?.fire() }
        timer = t
        t.resume()
    }

    private func fire() {
        let now = Date()
        var due: [CronJob] = []
        for i in jobs.indices {
            guard let next = jobs[i].nextRun, next <= now else { continue }
            due.append(jobs[i])
            if jobs[i].at != nil {
                // Ran once: it stays in the list, off.
                jobs[i].enabled = false
                jobs[i].nextRun = nil
            } else {
                jobs[i].nextRun = jobs[i].next(after: now)
            }
        }
        if !due.isEmpty {
            save()
            onChange?()
        }
        arm()
        for job in due { start?(job) }
    }
}

struct CronError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
