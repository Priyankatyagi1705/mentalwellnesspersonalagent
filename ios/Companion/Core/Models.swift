import Foundation

struct Signals: Codable, Equatable {
    var messages: [Message] = []
    var sleep: [SleepNight] = []
    var journal: [JournalEntry] = []
    var calendar: [CalendarEvent] = []
    var notes: [JournalEntry] = []
    var playlists: [Playlist] = []
    var places: [Place] = []
    var people: [Person] = []
    /// What the person said helps on a bad night, in their own picks.
    var helps: [Help] = []
}
/// kind: person, place, music, food, space, custom
struct Help: Codable, Equatable, Identifiable { var id: String; var title: String; var detail: String; var kind: String }
struct Message: Codable, Equatable, Identifiable { var id: String; var at: Date; var chat: String; var fromMe: Bool; var text: String }
/// `day` is the evening the night began on, "YYYY-MM-DD".
struct SleepNight: Codable, Equatable, Identifiable { var day: String; var hours: Double; var id: String { day } }
struct JournalEntry: Codable, Equatable, Identifiable { var id: String; var at: Date; var text: String }
struct CalendarEvent: Codable, Equatable, Identifiable { var id: String; var start: Date; var end: Date; var title: String }
struct Playlist: Codable, Equatable, Identifiable { var id: String; var name: String; var sharedWith: String?; var songs: [String] }
struct Place: Codable, Equatable, Identifiable { var id: String; var name: String; var kind: String; var lat: Double; var lon: Double; var driveMinutes: Int; var walkMinutes: Int }
struct Person: Codable, Equatable, Identifiable { var id: String; var name: String; var relation: String; var trusted: Bool; var lastSeen: String? }

/// One visible piece of agent work. `source`: messages, sleep, journal, notes, calendar, music, location, sky, people, memory, thinking
struct Step: Codable, Equatable, Identifiable { var id: String; var source: String; var title: String; var detail: String }

struct Evidence: Codable, Equatable, Identifiable {
    var id: String
    var source: String
    /// Short observed fact, e.g. "4 late-night texts to Sam"
    var fact: String
    /// Days it happened on, "YYYY-MM-DD"
    var days: [String]
    /// The person's own words, copied exactly, when useful
    var quote: String?
}
struct Insight: Codable, Equatable, Identifiable {
    var id: String
    var headline: String        // "Sunday evenings look like your hardest time"
    var why: String             // interpretation, one or two sentences
    var weekday: Int            // 1 = Sunday
    var startHour: Int          // 24h
    var endHour: Int
    var confidence: String      // low, medium, high
    var evidence: [Evidence]
}
struct PlanItem: Codable, Equatable, Identifiable {
    var id: String
    var at: Date
    var kind: String            // leave, walk, sunset, meal, call, rest, music
    var title: String
    var detail: String
    var placeId: String?
    /// ready, askFirst (involves another person who has not been asked), asked, confirmed, declined
    var status: String?
}
struct DraftMessage: Codable, Equatable { var to: String; var text: String }
struct Sky: Codable, Equatable {
    var sunset: Date
    /// 0...1 chance of a colorful sky, worked out from forecast cloud layers
    var pinkChance: Double
    var summary: String
    var live: Bool              // true when it came from a real forecast
}
struct Plan: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var intro: String
    var day: String
    var items: [PlanItem]
    var sky: Sky?
    var songs: [String]
    var message: DraftMessage?
    var place: Place?
    var notification: String    // discreet lock-screen text
    var notifyAt: Date
}
struct Memory: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var detail: String
    var kind: String            // pattern, source, person, helps, preference
}

struct AgentEvent: Codable {
    var type: String
    var step: Step?
    var insight: Insight?
    var plan: Plan?
    var text: String?
    var message: String?
    var audioUrl: String?
}
struct LatestPlan: Codable { var plan: Plan?; var preparedBy: String?; var preparedAt: Date? }
struct SendResult: Codable { var status: String; var reply: String?; var simulated: Bool? }
/// One thing the agent just did, from its own log: which service, and how long it took. Never anyone's words.
struct Deed: Codable, Equatable { var tool: String; var partner: String; var status: String; var ms: Int?; var ok: Bool? }
struct Health: Codable { var ok: Bool; var sprite: String?; var model: String?; var connector: String?; var partners: [String: String]? }
struct Keepsake: Codable, Equatable { var title: String; var markdown: String; var savedTo: String; var url: String? }

extension JSONDecoder {
    static let companion: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            let f = ISO8601DateFormatter()
            if let x = f.date(from: s) { return x }
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let x = f.date(from: s) { return x }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Bad date \(s)"))
        }
        return d
    }()
}
extension JSONEncoder {
    static let companion: JSONEncoder = {
        let e = JSONEncoder()
        // With this phone's offset, so a text after midnight keeps its own date.
        e.dateEncodingStrategy = .custom { date, enc in var c = enc.singleValueContainer(); try c.encode(Week.iso(date)) }
        return e
    }()
}

enum Words {
    /// "Sam", "Sam and Maya", "Sam, Maya and Mom".
    static func list(_ names: [String]) -> String {
        names.count < 2 ? names.first ?? "" : names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
    /// "16:00" becomes "4 PM", and "Sunday, 2027-01-03" becomes "Sunday".
    static func spoken(_ text: String) -> String {
        var s = text.replacingOccurrences(of: #",?\s*(\bon\s+)?\(?\b\d{4}-\d{2}-\d{2}\b\)?"#, with: "", options: .regularExpression)
        while let r = s.range(of: #"\b(1[3-9]|2[0-3]):[0-5]\d\b"#, options: .regularExpression) {
            let p = s[r].split(separator: ":"), h = Int(p[0])! - 12
            s.replaceSubrange(r, with: p[1] == "00" ? "\(h) PM" : "\(h):\(p[1]) PM")
        }
        return s.replacingOccurrences(of: #"PM\s?PM"#, with: "PM", options: [.regularExpression, .caseInsensitive])
    }
    /// The agent sometimes writes about the person by name. On their own phone it should say "your".
    static func toYou(_ text: String, name: String) -> String {
        guard !name.isEmpty else { return text }
        return ["'s", "\u{2019}s"].reduce(text) { $0.replacingOccurrences(of: name + $1, with: "your") }
    }
}

extension Signals {
    /// The same signals, for comparing. The first thing they told it is stamped with the clock, which moves.
    var ignoringTimes: Signals { var s = self; for i in s.notes.indices where s.notes[i].id == "told-first" { s.notes[i].at = .distantPast }; return s }
}
