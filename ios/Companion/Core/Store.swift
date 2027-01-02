import SwiftUI
import Observation

/// Every full-screen moment in the app, in story order.
enum Stage: String, CaseIterable, Codable {
    case welcome, connect, helps, reading, insight, home, plan, walk, checkin, learned, memory, safety
}
enum SourceKind: String, CaseIterable, Identifiable, Codable {
    case messages, journal, notes, health, calendar, music, location
    var id: String { rawValue }
}

/// The one app model. Screens read it and call its methods; they never call the network themselves.
@MainActor @Observable final class Store {
    var stage: Stage = .welcome
    var name = ""
    var topic = ""
    /// What they chose to add about it, in their own words.
    var told = ""
    /// What they shared with it day to day, newest last.
    var moments: [Moment] = []
    /// Companion reaching out, until they answer or wave it off.
    var notice: Notice?
    /// "Not this time" taps, by sign.
    var misses: [String: Int] = [:]
    var lastNotice: Date?
    var connected: Set<SourceKind> = []
    /// The chats they chose, by name. Only these are read.
    var chats: [String] = []
    var signals = Signals()
    var steps: [Step] = []
    var insight: Insight?
    var plan: Plan?
    var planPreparedBy: String?
    /// Plan items the person picked for tonight.
    var picked: Set<String> = []
    /// They asked for space: Companion stays quiet tonight.
    var wantsSpace = false
    var messageStatus: MessageStatus = .none
    var reply: String?
    var memories: [Memory] = []
    var learned: [Memory] = []
    var feeling: String?
    var working = false
    var problem: String?
    /// Voice: what Companion heard and said last.
    var talk: TalkState = .idle
    var heard = ""
    var said = ""
    /// 0...1 microphone or speech level, drives the creature and the waveform.
    var level: Double = 0
    /// True when showing the bundled recording because the agent could not be reached.
    var offline = false

    /// A screen may set this for a late moment (the end of Learned, a talk at night). Cleared on every stage change.
    var lateHour = false
    var isNight: Bool { lateHour || stage == .checkin || (stage == .home && smallHours) }
    /// Ten at night to five in the morning, when a bright screen is the last thing anyone needs.
    var smallHours: Bool { let h = Week.calendar.component(.hour, from: now); return h >= 22 || h < 5 }

    enum TalkState: Equatable { case idle, listening, thinking, speaking, denied }
    enum MessageStatus: Equatable { case none, sending, sent, replied, skipped }

    /// A text for the person to send themselves, from their own phone. RootView shows Messages when this is set.
    var outgoing: DraftMessage?

    /// Autoplay only: shows a screen's closing moment, as if its button had been pressed. Cleared on every stage change.
    var cue: Cue?
    enum Cue: String { case planSet }

    /// Which tab home is on. Kept here so coming back lands where the person left.
    var tab: HomeTab = .today
    enum HomeTab: String { case today, insights, you }

    /// Counts screen changes, so the newest screen is always on top.
    var visit = 0

    @ObservationIgnored let agent: AgentClient
    @ObservationIgnored let options: Launch
    @ObservationIgnored let recorded: RecordedAgent
    @ObservationIgnored let voice = Voice()
    @ObservationIgnored let notifier = Notifier()
    @ObservationIgnored var job: Job?
    @ObservationIgnored var talkTask: Task<Void, Never>?
    @ObservationIgnored var talkID = UUID()
    @ObservationIgnored var setup: Task<Void, Error>?
    @ObservationIgnored var confirming: Task<Void, Never>?
    /// The picks the agent already knows about.
    @ObservationIgnored var picksSent: (plan: String, picked: Set<String>)?
    @ObservationIgnored var signalsSent: Signals?
    @ObservationIgnored var keepsBetweenLaunches = false

    /// One long piece of work at a time. Starting another cancels it.
    struct Job { var id: UUID; var name: String; var task: Task<Void, Never> }

    init(agent: AgentClient, options: Launch = Launch(), pace: Double = 1) {
        self.agent = agent
        self.options = options
        let clock = options.fixedNow ?? (options.useSample ? SampleLife.thursday() : Date())
        recorded = agent as? RecordedAgent ?? RecordedAgent(target: Week.sunday(after: clock), pace: pace)
        offline = agent is RecordedAgent
        voice.muted = options.mute
    }

    var sampleMode: Bool { options.useSample }
    /// What the agent is told the time is. The sample story starts on the Thursday before the hard day.
    var now: Date { options.fixedNow != nil ? options.now : sampleMode ? SampleLife.thursday() : Date() }
    /// The Sprite, or the bundled recording once the Sprite could not be reached.
    var client: AgentClient { offline ? recorded : agent }

    func go(_ s: Stage) {
        // What was said belongs to the screen it was said on.
        if s != stage, talk == .idle { said = ""; heard = "" }
        if s != stage { problem = nil }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.9)) { if s != stage { visit += 1 }; stage = s; lateHour = false; cue = nil }
    }
}

/// Implemented by LiveAgent (the Sprite) and RecordedAgent (bundled fixture).
protocol AgentClient: Sendable {
    func health() async throws -> Health
    func activity() async throws -> [Deed]
    func startSession(name: String, topic: String, now: Date) async throws
    func send(_ signals: Signals) async throws
    func understand() -> AsyncThrowingStream<AgentEvent, Error>
    func feedback(insightId: String, right: Bool, text: String?) -> AsyncThrowingStream<AgentEvent, Error>
    func makePlan() -> AsyncThrowingStream<AgentEvent, Error>
    func latestPlan() async throws -> LatestPlan
    func choose(planId: String, picked: [String], space: Bool) async throws
    func sendMessage(planId: String, text: String) async throws -> SendResult
    func checkin(planId: String, feeling: String) async throws -> [Memory]
    func talk(audio: Data?, text: String?, context: String) -> AsyncThrowingStream<AgentEvent, Error>
    func audio(_ url: String) async throws -> Data
    func keepsake(planId: String) async throws -> Keepsake
    func memories() async throws -> [Memory]
    func forget(_ id: String) async throws
    func forgetEverything() async throws
}
