import Foundation

/// Plays a bundled recording when the agent can't be reached. The recording is of the sample life,
/// so it is never used for a real person's data, and the app says it is showing a recording.
final class RecordedAgent: AgentClient, @unchecked Sendable {
    /// The Sunday the bundled recordings were made for.
    private static let recordedSunday = "2027-01-03"

    private let target: Date
    private let pace: Double
    private let lock = NSLock()
    private var signals: Signals?
    private var kept: [Memory] = []
    private var insight: Insight?
    private var plan: Plan?

    /// `pace` multiplies the waits. 0 plays at once, for tests.
    init(target: Date, pace: Double = 1) { self.target = target; self.pace = pace }

    // MARK: Fixtures

    static func events(_ name: String, target: Date) -> [AgentEvent] {
        guard let url = Bundle.main.url(forResource: name + ".ndjson", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return shifted(text, to: target).split(separator: "\n").compactMap { NDJSON.event(String($0)) }
    }
    /// Moves every date so the recorded Sunday becomes `target`. Clock times stay the same across daylight saving.
    static func shifted(_ text: String, to target: Date) -> String {
        guard let from = Week.date(day: planDay(text) ?? recordedSunday) else { return text }
        let calendar = Week.calendar
        let days = calendar.dateComponents([.day], from: from, to: calendar.startOfDay(for: target)).day ?? 0
        let pattern = try! NSRegularExpression(pattern: #"(?<!\d)(\d{4}-\d{2}-\d{2})(T\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2}))?(?!\d)"#)
        let source = text as NSString
        var out = "", last = 0
        for m in pattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            out += source.substring(with: NSRange(location: last, length: m.range.location - last))
            let whole = source.substring(with: m.range)
            last = m.range.location + m.range.length
            if m.range(at: 2).location == NSNotFound {
                out += Week.date(day: whole).flatMap { calendar.date(byAdding: .day, value: days, to: $0) }.map(Week.day) ?? whole
            } else if let wall = wallClock(whole) {
                out += calendar.date(byAdding: .day, value: days, to: wall).map(Week.iso) ?? whole
            } else { out += whole }
        }
        return out + source.substring(from: last)
    }
    private static func planDay(_ text: String) -> String? {
        for line in text.split(separator: "\n") { if let p = NDJSON.event(String(line))?.plan { return p.day } }
        return nil
    }
    /// 7 PM in the recording is 7 PM here, wherever here is.
    private static func wallClock(_ iso: String) -> Date? {
        if iso.hasSuffix("Z") { return Week.parse(iso) }
        guard let cut = iso.range(of: #"(\.\d+)?[+-]\d{2}:?\d{2}$"#, options: .regularExpression) else { return nil }
        return Week.parse(String(iso[..<cut.lowerBound]))
    }

    private func play(_ events: [AgentEvent]) -> AsyncThrowingStream<AgentEvent, Error> {
        let pace = pace
        return AsyncThrowingStream { c in
            let task = Task {
                for (i, e) in events.enumerated() {
                    let wait: Double = switch e.type {
                    case "step": i == 0 ? 0.5 : 0.95 + Double(i % 3) * 0.25
                    case "insight", "plan": 1.6
                    case "heard": 0.7
                    case "reply": 0.9
                    default: 0.1
                    }
                    do { try await Task.sleep(for: .seconds(wait * pace)) } catch { c.finish(throwing: CancellationError()); return }
                    c.yield(e)
                }
                if events.isEmpty { c.finish(throwing: AgentFailure.unreachable) } else { c.finish() }
            }
            c.onTermination = { _ in task.cancel() }
        }
    }
    private func pause(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds * pace)) }

    // MARK: AgentClient

    func health() async throws -> Health { Health(ok: true) }
    func activity() async throws -> [Deed] { [] }
    func startSession(name: String, topic: String, now: Date) async throws {}
    func send(_ signals: Signals) async throws { lock.withLock { self.signals = signals } }

    func understand() -> AsyncThrowingStream<AgentEvent, Error> {
        let events = Self.events("understand", target: target).compactMap(onlyShared)
        lock.withLock { insight = events.compactMap(\.insight).last }
        return play(events)
    }
    /// Leaves out anything about a source the person did not connect.
    private func onlyShared(_ event: AgentEvent) -> AgentEvent? {
        guard let s = lock.withLock({ signals }) else { return event }
        func has(_ source: String) -> Bool {
            switch source {
            case "messages": s.messages.contains { $0.chat == "Sam" }
            case "sleep": !s.sleep.isEmpty
            case "journal": !s.journal.isEmpty
            case "notes": !s.notes.isEmpty
            case "calendar": !s.calendar.isEmpty
            case "music": !s.playlists.isEmpty
            case "location": !s.places.isEmpty
            default: true
            }
        }
        var e = event
        if let step = e.step, !has(step.source) { return nil }
        if var i = e.insight {
            i.evidence.removeAll { !has($0.source) }
            if i.evidence.count < 3 { i.confidence = i.evidence.count < 2 ? "low" : "medium" }
            e.insight = i
        }
        return e
    }

    func feedback(insightId: String, right: Bool, text: String?) -> AsyncThrowingStream<AgentEvent, Error> {
        guard !right, let text, var i = lock.withLock({ insight }) ?? Self.events("understand", target: target).compactMap(\.insight).last else {
            return play([AgentEvent(type: "done")])
        }
        // A recording can't rethink. It keeps the person's words and lowers its certainty.
        i.confidence = "low"
        i.why = "You told me: \u{201C}\(text)\u{201D} I've kept that, and I'm holding this more loosely. I'll look again once I'm back online."
        lock.withLock { insight = i }
        return play([AgentEvent(type: "step", step: Step(id: "f1", source: "memory", title: "Keeping what you told me", detail: "In your words")),
                     AgentEvent(type: "insight", insight: i), AgentEvent(type: "done")])
    }
    func makePlan() -> AsyncThrowingStream<AgentEvent, Error> {
        let events = Self.events("plan", target: target)
        lock.withLock { plan = events.compactMap(\.plan).last }
        return play(events)
    }
    func latestPlan() async throws -> LatestPlan { LatestPlan(plan: lock.withLock { plan }) }
    func choose(planId: String, picked: [String], space: Bool) async throws {}
    func sendMessage(planId: String, text: String) async throws -> SendResult {
        try await pause(2.4)
        return SendResult(status: "sent", reply: "Yes!! I'm free, and I've missed you. 7 is perfect", simulated: true)
    }
    func checkin(planId: String, feeling: String) async throws -> [Memory] {
        try await pause(0.8)
        let learned: [Memory] = switch feeling {
        case "better": [Memory(id: "r-sunset", title: "Getting outside before 7 helped", detail: "I'll suggest a sunset again when a hard evening is coming.", kind: "helps"),
                        Memory(id: "r-maya", title: "Maya is a good person to ask", detail: "I'll always check with you before writing to her.", kind: "person")]
        case "harder": [Memory(id: "r-hard", title: "This plan wasn't enough on its own", detail: "Next time I'll keep it smaller, and put people you trust first.", kind: "preference")]
        default: [Memory(id: "r-same", title: "This one didn't change much", detail: "I'll try something different next time.", kind: "preference")]
        }
        lock.withLock { kept.removeAll { $0.id.hasPrefix("r-") }; kept += learned }
        return learned
    }
    func talk(audio: Data?, text: String?, context: String) -> AsyncThrowingStream<AgentEvent, Error> {
        if let audio, audio == Self.sampleClip { return play(Self.events("talk", target: target)) }
        guard let text else {
            return play([AgentEvent(type: "reply", text: "I'm offline, so I couldn't make out your voice. You can type it and I'll keep it."), AgentEvent(type: "done")])
        }
        lock.withLock { kept.append(Memory(id: "said-\(UUID().uuidString.prefix(6))", title: "Something you told me", detail: text, kind: "preference")) }
        return play([AgentEvent(type: "heard", text: text),
                     AgentEvent(type: "reply", text: "I've kept that. I'm offline right now, so I'll think it over properly when I'm back."), AgentEvent(type: "done")])
    }
    /// The spoken line used by `-autoplay`.
    static var sampleClip: Data? { Bundle.main.url(forResource: "autoplay-talk", withExtension: "m4a").flatMap { try? Data(contentsOf: $0) } }

    func audio(_ url: String) async throws -> Data { throw AgentFailure.unreachable }
    func keepsake(planId: String) async throws -> Keepsake {
        try await pause(0.8)
        let (i, p) = lock.withLock { (insight, plan) }
        var lines = ["# My week"]
        if let i { lines += ["", i.headline + ".", ""] + i.evidence.map { "- " + $0.fact } }
        if let p { lines += ["", "## " + p.title, ""] + p.items.map { "- " + $0.title } }
        return Keepsake(title: "My week", markdown: lines.joined(separator: "\n"), savedTo: "local")
    }
    func memories() async throws -> [Memory] {
        lock.withLock {
            var out: [Memory] = []
            if let insight { out.append(Memory(id: "pattern-" + insight.id, title: insight.headline, detail: insight.why, kind: "pattern")) }
            if let s = signals {
                func source(_ id: String, _ title: String, _ detail: String, _ count: Int) { if count > 0 { out.append(Memory(id: "source-" + id, title: title, detail: detail, kind: "source")) } }
                source("messages", "Messages", "\(s.messages.count) messages with \(Words.list(Set(s.messages.map(\.chat)).sorted()))", s.messages.count)
                source("health", "Sleep", "\(s.sleep.count) nights", s.sleep.count)
                source("journal", "Journal", "\(s.journal.count) entries", s.journal.count)
                source("notes", "Notes", "\(s.notes.count) notes", s.notes.count)
                source("calendar", "Calendar", "\(s.calendar.count) events", s.calendar.count)
                source("music", "Music", "\(s.playlists.count) playlists", s.playlists.count)
                source("location", "Places", "\(s.places.count) places nearby", s.places.count)
                out += s.helps.map { Memory(id: $0.id, title: $0.title, detail: $0.detail, kind: "helps") }
            }
            return out + kept
        }
    }
    func forget(_ id: String) async throws {
        lock.withLock {
            kept.removeAll { $0.id == id }
            signals?.helps.removeAll { $0.id == id }
            if id.hasPrefix("pattern-") { insight = nil }
            if id.hasPrefix("source-"), let kind = SourceKind(rawValue: String(id.dropFirst(7))) { signals?.remove(kind) }
        }
    }
    func forgetEverything() async throws { lock.withLock { signals = nil; kept = []; insight = nil; plan = nil } }
}

extension Signals {
    mutating func remove(_ kind: SourceKind) {
        switch kind {
        case .messages: messages = []
        case .journal: journal = []
        case .notes: notes = []
        case .health: sleep = []
        case .calendar: calendar = []
        case .music: playlists = []
        case .location: places = []
        }
    }
}
