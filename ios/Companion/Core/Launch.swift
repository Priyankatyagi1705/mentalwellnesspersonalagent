import Foundation

/// Launch arguments, for demos and tests.
/// `-stage plan` `-now 2027-01-03T17:00:00-08:00` `-offline` `-useSample NO` `-demoNotify 5`
/// `-autoplay` (hands-free story, for filming) `-pace 1.5` (slower) `-fresh` (ignore what was saved) `-mute`
/// `-sayClip /path/to.m4a` (stands in for the microphone, debug builds only)
struct Launch: Sendable {
    var stage: Stage?
    var fixedNow: Date?
    var offline = false
    var useSample = true
    var demoNotify: Double?
    var autoplay = false
    var fresh = false
    var mute = false
    /// A few seconds in, plays a sample moment: a name in a group chat and a fast heart.
    var moment = false
    /// A spoken clip to use where the microphone would be, so a filmed run never records the room.
    var sayClip: String?
    /// Shows where the screen is touched, for filming.
    var touches = false
    /// Multiplies every wait in the recording and in autoplay.
    var pace = 1.0

    static let current = Launch(CommandLine.arguments)

    init(_ args: [String] = []) {
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count, !args[i + 1].hasPrefix("-") else { return nil }
            return args[i + 1]
        }
        stage = value("-stage").flatMap { Stage(rawValue: $0.lowercased()) }
        fixedNow = value("-now").flatMap(Week.parse)
        offline = args.contains("-offline")
        if let v = value("-useSample")?.lowercased() { useSample = !["no", "false", "0"].contains(v) }
        autoplay = args.contains("-autoplay")
        mute = args.contains("-mute")
        moment = args.contains("-moment")
        fresh = args.contains("-fresh")
        sayClip = value("-sayClip")
        touches = args.contains("-touches")
        if let p = value("-pace").flatMap(Double.init), p > 0 { pace = p }
        demoNotify = value("-demoNotify").flatMap(Double.init)
    }
    /// Time the app started, so an overridden clock still ticks.
    private static let started = Date()
    var now: Date { fixedNow.map { $0.addingTimeInterval(Date().timeIntervalSince(Launch.started)) } ?? Date() }
}

/// Date arithmetic around the coming Sunday, in the phone's own time zone.
enum Week {
    static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }

    /// Start of the coming Sunday. Today counts when it is Sunday, until 11 PM.
    static func sunday(after now: Date) -> Date {
        let c = calendar, today = c.startOfDay(for: now), weekday = c.component(.weekday, from: now)
        if weekday == 1 { return c.component(.hour, from: now) < 23 ? today : c.date(byAdding: .day, value: 7, to: today)! }
        return c.date(byAdding: .day, value: 8 - weekday, to: today)!
    }
    /// `days` from `base`, at a wall-clock time. Hours of 24 or more land on the next date.
    static func at(_ base: Date, _ days: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let c = calendar
        let d = c.date(byAdding: .day, value: days + hour / 24, to: c.startOfDay(for: base))!
        return c.date(bySettingHour: hour % 24, minute: minute, second: 0, of: d) ?? d
    }
    static func day(_ date: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }
    static func date(day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
    static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            local.dateFormat = format
            if let d = local.date(from: s) { return d }
        }
        return nil
    }
    /// ISO-8601 with this phone's offset.
    static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter(); f.timeZone = .current; return f.string(from: date)
    }
}
