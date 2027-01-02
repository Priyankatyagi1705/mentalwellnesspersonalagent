import Foundation

extension Store {
    /// The store the app starts with.
    static func launch(_ options: Launch = .current) -> Store {
        let clock = options.fixedNow ?? (options.useSample ? SampleLife.thursday() : Date())
        let live = options.offline ? nil : AgentAddress.fromBundle().map { LiveAgent($0) }
        let store: Store
        if options.useSample {
            store = Store(agent: live ?? RecordedAgent(target: Week.sunday(after: clock), pace: options.pace), options: options, pace: options.pace)
        } else {
            store = Store(agent: live ?? NoAgent(), options: options)
        }
        if let stage = options.stage {
            store.fill(upTo: stage)
            // These words came from the recording, so say so.
            store.offline = true
            if stage == .reading { Task { await store.read() } }
        } else if !options.autoplay, !options.fresh {
            Snapshot.restore(into: store)
            store.keepsBetweenLaunches = true
        } else { store.keepsBetweenLaunches = false }
        return store
    }

    /// One screen with sample state, for pictures.
    static func sample(_ stage: Stage, options: Launch = .current) -> Store {
        let clock = options.fixedNow ?? SampleLife.thursday()
        let store = Store(agent: RecordedAgent(target: Week.sunday(after: clock)), options: options)
        store.fill(upTo: stage)
        store.offline = options.offline
        return store
    }

    func sampleSignals(for kinds: Set<SourceKind>, chats: [String]) -> Signals {
        let life = SampleLife(now: now)
        var s = life.everything
        if !chats.isEmpty { s.messages = life.messages(in: chats) }
        for kind in SourceKind.allCases where !kinds.contains(kind) { s.remove(kind) }
        return s
    }

    /// Sample state as it would be on arriving at `stage`.
    func fill(upTo stage: Stage) {
        self.stage = stage
        guard stage != .welcome else { return }
        name = "Riya"; topic = "A breakup"
        if stage == .connect { return }
        connected = Set(SourceKind.allCases); chats = ["Sam"]
        signals = SampleLife(now: now).everything
        if stage == .helps { signals.helps = []; return }
        let target = Week.sunday(after: now)
        let understood = RecordedAgent.events("understand", target: target), planned = RecordedAgent.events("plan", target: target)
        if stage == .reading { steps = Array(understood.compactMap(\.step).prefix(4)); working = true; return }
        steps = understood.compactMap(\.step)
        insight = understood.compactMap(\.insight).last
        if stage == .insight { return }
        plan = planned.compactMap(\.plan).last
        planPreparedBy = "automation"
        if stage == .home || stage == .plan { return }
        picked = Set(plan?.items.map(\.id) ?? [])
        messageStatus = .replied
        reply = "Yes!! I'm free, and I've missed you. 7 is perfect"
        mark("Maya", "confirmed")
        if stage == .walk || stage == .checkin || stage == .safety { return }
        feeling = "better"
        learned = [Memory(id: "r-sunset", title: "Getting outside before 7 helped", detail: "I'll suggest a sunset again when a hard evening is coming.", kind: "helps"),
                   Memory(id: "r-maya", title: "Maya is a good person to ask", detail: "I'll always check with you before writing to her.", kind: "person")]
        if stage == .memory {
            memories = [insight.map { Memory(id: "pattern-1", title: $0.headline, detail: $0.why, kind: "pattern") },
                        Memory(id: "source-messages", title: "Messages", detail: "\(signals.messages.count) messages with Sam", kind: "source"),
                        Memory(id: "source-health", title: "Sleep", detail: "\(signals.sleep.count) nights", kind: "source"),
                        Memory(id: "source-calendar", title: "Calendar", detail: "\(signals.calendar.count) events", kind: "source")].compactMap { $0 } + learned
            Task { [self] in try? await recorded.send(signals) }
        }
    }
}

/// Stands in when a real person has no agent set up: every call says so, and nothing is invented.
struct NoAgent: AgentClient {
    private func none() -> AsyncThrowingStream<AgentEvent, Error> { .init { $0.finish(throwing: AgentFailure.unreachable) } }
    func health() async throws -> Health { throw AgentFailure.unreachable }
    func activity() async throws -> [Deed] { [] }
    func startSession(name: String, topic: String, now: Date) async throws { throw AgentFailure.unreachable }
    func send(_ signals: Signals) async throws { throw AgentFailure.unreachable }
    func understand() -> AsyncThrowingStream<AgentEvent, Error> { none() }
    func feedback(insightId: String, right: Bool, text: String?) -> AsyncThrowingStream<AgentEvent, Error> { none() }
    func makePlan() -> AsyncThrowingStream<AgentEvent, Error> { none() }
    func latestPlan() async throws -> LatestPlan { throw AgentFailure.unreachable }
    func choose(planId: String, picked: [String], space: Bool) async throws { throw AgentFailure.unreachable }
    func sendMessage(planId: String, text: String) async throws -> SendResult { throw AgentFailure.unreachable }
    func checkin(planId: String, feeling: String) async throws -> [Memory] { throw AgentFailure.unreachable }
    func talk(audio: Data?, text: String?, context: String) -> AsyncThrowingStream<AgentEvent, Error> { none() }
    func audio(_ url: String) async throws -> Data { throw AgentFailure.unreachable }
    func keepsake(planId: String) async throws -> Keepsake { throw AgentFailure.unreachable }
    func memories() async throws -> [Memory] { throw AgentFailure.unreachable }
    func forget(_ id: String) async throws { throw AgentFailure.unreachable }
    func forgetEverything() async throws {}
}
