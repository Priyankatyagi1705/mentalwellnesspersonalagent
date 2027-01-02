import Foundation

/// What survives a relaunch, so tapping Sunday's notification finds Sunday's plan. Raw messages, sleep and journal are never written to disk.
struct Snapshot: Codable {
    var sample: Bool
    var sessionId: String?
    var name: String
    var topic: String
    var connected: Set<SourceKind>
    var chats: [String]?
    var insight: Insight?
    var plan: Plan?
    var planPreparedBy: String?
    var picked: Set<String>
    var wantsSpace: Bool
    var asked: String
    var reply: String?
    var learned: [Memory]
    var offline: Bool
    /// Only what was tried and whether it helped. Their words are never written to disk.
    var moments: [Moment]?
    var misses: [String: Int]?
    var lastNotice: Date?

    private static var file: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appending(path: "companion-state.json")
    }

    @MainActor static func save(_ s: Store) {
        guard let file, let insight = s.insight, s.stage != .insight, s.stage != .reading else { return }
        let asked = switch s.messageStatus { case .sent: "sent"; case .replied: "replied"; case .skipped: "skipped"; default: "none" }
        let shot = Snapshot(sample: s.sampleMode, sessionId: (s.agent as? LiveAgent)?.sessionId, name: s.name, topic: s.topic, connected: s.connected,
                            chats: s.chats, insight: insight, plan: s.plan, planPreparedBy: s.planPreparedBy, picked: s.picked,
                            wantsSpace: s.wantsSpace, asked: asked, reply: s.reply, learned: s.learned, offline: s.offline,
                            moments: s.moments.filter { $0.did != nil }.suffix(60).map { var m = $0; m.text = ""; return m }, misses: s.misses, lastNotice: s.lastNotice)
        guard let data = try? JSONEncoder.companion.encode(shot) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try? data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try? data.write(to: file, options: .atomic)
        #endif
    }
    static func delete() { if let file { try? FileManager.default.removeItem(at: file) } }

    @MainActor static func restore(into s: Store) {
        guard let file, let data = try? Data(contentsOf: file), let shot = try? JSONDecoder.companion.decode(Snapshot.self, from: data),
              shot.sample == s.sampleMode, shot.offline || shot.sessionId != nil else { return }
        // Last week's plan is over.
        let current = shot.plan.map { $0.day >= Week.day(s.now) } ?? true
        s.name = shot.name; s.topic = shot.topic; s.connected = shot.connected; s.chats = shot.chats ?? []
        s.insight = shot.insight; s.learned = shot.learned; s.moments = shot.moments ?? []; s.misses = shot.misses ?? [:]; s.lastNotice = shot.lastNotice
        if current {
            s.plan = shot.plan; s.planPreparedBy = shot.planPreparedBy; s.picked = shot.picked; s.wantsSpace = shot.wantsSpace; s.reply = shot.reply
            s.messageStatus = switch shot.asked { case "sent": .sent; case "replied": .replied; case "skipped": .skipped; default: .none }
        }
        if s.sampleMode { s.signals = s.sampleSignals(for: shot.connected, chats: shot.chats ?? []) }
        if shot.offline { s.offline = true } else { (s.agent as? LiveAgent)?.sessionId = shot.sessionId; s.signalsSent = s.signals }
        s.stage = .home
    }
}
