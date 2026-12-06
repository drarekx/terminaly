import Foundation

/// A scheduled task of a project: at its time the session host starts a session in the project's folder
/// that runs `command` (with `prompt`, if any). Kept by the host in `crons.json` of the state dir; the app,
/// the CLI and agents (`tly cron`) only ask the host.
public struct CronJob: Codable, Hashable, Identifiable, Sendable {
    /// Also the id of the session each run starts: one task shows as one session, started again every time.
    public var id: UUID
    /// The project it belongs to, and where it runs.
    public var folder: String
    public var title: String
    /// Why it exists, in the words of whoever asked for it.
    public var purpose: String
    /// Five-field cron expression (local time). nil for a task that runs once, at `at`.
    public var schedule: String?
    public var at: Date?
    public var command: String
    public var prompt: String?
    public var enabled: Bool
    /// Leave the session open when the run is done. nil or false: it stops (a scheduled run has nobody
    /// in front of it; the conversation can be resumed).
    public var keepOpen: Bool?
    public var createdAt: Date
    /// The session `tly cron add` was run in.
    public var createdBy: UUID?
    public var lastRun: Date?
    /// Why the last run did not start.
    public var lastError: String?
    public var runs: Int
    /// Filled in by the host when it answers; not what decides the next run after a restart.
    public var nextRun: Date?

    public init(id: UUID = UUID(), folder: String, title: String, purpose: String, schedule: String? = nil, at: Date? = nil,
                command: String, prompt: String? = nil, enabled: Bool = true, keepOpen: Bool = false,
                createdAt: Date = Date(), createdBy: UUID? = nil) {
        self.id = id
        self.folder = folder
        self.title = title
        self.purpose = purpose
        self.schedule = schedule
        self.at = at
        self.command = command
        self.prompt = prompt
        self.enabled = enabled
        self.keepOpen = keepOpen ? true : nil
        self.createdAt = createdAt
        self.createdBy = createdBy
        self.runs = 0
    }

    public static let maxJobs = 200

    /// What is wrong with it, or nil.
    public var problem: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "a scheduled task needs a title" }
        if command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "a scheduled task needs a command" }
        if let prompt, prompt.isEmpty { return "the prompt is empty" }
        switch (schedule, at) {
        case (nil, nil): return "a scheduled task needs a schedule or a time"
        case (.some, .some): return "a scheduled task has a schedule or a time, not both"
        case (.some(let s), nil): return CronExpression(s) == nil ? "invalid schedule \"\(s)\": five fields, minute hour day month weekday" : nil
        case (nil, .some): return nil
        }
    }

    /// When it runs next, counting from `date`. nil: never (a one-off that already ran, or is off).
    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        guard enabled else { return nil }
        if let at { return lastRun == nil ? at : nil }
        return schedule.flatMap(CronExpression.init)?.next(after: date, calendar: calendar)
    }

    /// `--at`: "2026-12-07 09:00", "2026-12-07T09:00", "09:00" (today, or tomorrow if that has passed) or ISO 8601 with zone.
    public static func parseAt(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if let d = ISO8601DateFormatter().date(from: t) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss"] {
            f.dateFormat = format
            if let d = f.date(from: t) { return d }
        }
        let parts = t.split(separator: ":").map { Int($0) }
        guard parts.count == 2, let h = parts[0], let m = parts[1], (0...23).contains(h), (0...59).contains(m),
              let today = calendar.date(bySettingHour: h, minute: m, second: 0, of: now) else { return nil }
        return today > now ? today : calendar.date(byAdding: .day, value: 1, to: today)
    }

    /// `--in`: "90s", "30m", "2h", "1d", or several together ("1h30m").
    public static func parseIn(_ text: String, now: Date = Date()) -> Date? {
        var total = 0.0, digits = "", any = false
        for ch in text.lowercased() where ch != " " {
            if ch.isNumber { digits.append(ch); continue }
            guard let n = Double(digits), let unit = ["s": 1.0, "m": 60, "h": 3600, "d": 86400][ch] else { return nil }
            total += n * unit
            digits = ""
            any = true
        }
        guard any, digits.isEmpty, total > 0 else { return nil }
        return now.addingTimeInterval(total)
    }
}

/// A five-field cron expression: minute hour day-of-month month day-of-week. Each field takes `*`, numbers,
/// ranges (`1-5`), lists (`1,15`) and steps (`*/10`, `8-18/2`). Sunday is 0 or 7. As in cron, when both
/// day fields are restricted a day matching either one counts.
public struct CronExpression: Equatable, Sendable {
    let minutes: Set<Int>, hours: Set<Int>, days: Set<Int>, months: Set<Int>, weekdays: Set<Int>
    let anyDay: Bool, anyWeekday: Bool

    public init?(_ text: String) {
        let fields = text.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard fields.count == 5,
              let minutes = Self.field(fields[0], 0...59), let hours = Self.field(fields[1], 0...23),
              let days = Self.field(fields[2], 1...31), let months = Self.field(fields[3], 1...12),
              let weekdays = Self.field(fields[4], 0...7) else { return nil }
        self.minutes = minutes
        self.hours = hours
        self.days = days
        self.months = months
        self.weekdays = Set(weekdays.map { $0 == 7 ? 0 : $0 })
        anyDay = fields[2].hasPrefix("*") && !fields[2].contains("/")
        anyWeekday = fields[4].hasPrefix("*") && !fields[4].contains("/")
    }

    private static func field(_ text: String, _ bounds: ClosedRange<Int>) -> Set<Int>? {
        var out: Set<Int> = []
        for part in text.split(separator: ",", omittingEmptySubsequences: false) {
            let pieces = part.split(separator: "/", omittingEmptySubsequences: false)
            guard pieces.count <= 2, let range = pieces.first, !range.isEmpty else { return nil }
            var step = 1
            if pieces.count == 2 {
                guard let s = Int(pieces[1]), s > 0 else { return nil }
                step = s
            }
            let lo: Int, hi: Int
            if range == "*" {
                (lo, hi) = (bounds.lowerBound, bounds.upperBound)
            } else {
                let ends = range.split(separator: "-", omittingEmptySubsequences: false)
                guard ends.count <= 2, let a = Int(ends[0]) else { return nil }
                lo = a
                if ends.count == 2 {
                    guard let b = Int(ends[1]) else { return nil }
                    hi = b
                } else {
                    // "5/15": from 5 to the end, as cron takes it.
                    hi = pieces.count == 2 ? bounds.upperBound : a
                }
            }
            guard bounds.contains(lo), bounds.contains(hi), lo <= hi else { return nil }
            out.formUnion(stride(from: lo, through: hi, by: step))
        }
        return out.isEmpty ? nil : out
    }

    /// The first matching minute strictly after `date`.
    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard var t = calendar.date(from: parts)?.addingTimeInterval(60) else { return nil }
        // Each pass skips to the next month, day, hour or minute that can match: a few thousand at worst
        // ("0 0 29 2 *" between leap years).
        for _ in 0..<20_000 {
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: t)
            guard let month = c.month, let day = c.day, let hour = c.hour, let minute = c.minute, let weekday = c.weekday else { return nil }
            if !months.contains(month) {
                var first = DateComponents()
                first.year = c.year
                first.month = month + 1
                first.day = 1
                guard let next = calendar.date(from: first) else { return nil }
                t = next
                continue
            }
            let dayOK = days.contains(day), weekdayOK = weekdays.contains(weekday - 1)
            let matches = anyDay && anyWeekday ? true : anyDay ? weekdayOK : anyWeekday ? dayOK : (dayOK || weekdayOK)
            if !matches {
                guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: t)) else { return nil }
                t = next
                continue
            }
            if !hours.contains(hour) {
                t = t.addingTimeInterval(Double(60 - minute) * 60)
                continue
            }
            if !minutes.contains(minute) {
                t = t.addingTimeInterval(60)
                continue
            }
            return t
        }
        return nil
    }
}
