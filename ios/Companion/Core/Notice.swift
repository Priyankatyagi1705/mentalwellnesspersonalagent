import Foundation

/// A heart reading. `moving` is true on a walk or a run, when a fast heart means nothing.
struct Pulse: Equatable { var at: Date; var rate: Int; var usual: Int; var moving = false }

/// One thing that happened. Alone, it is never enough to speak up.
enum Sign: String, Codable, CaseIterable {
    case lateText, mention, heart, shortNight
    /// Something happened, rather than how the body is doing.
    var isEvent: Bool { self == .lateText || self == .mention }
}

/// Companion reaching out. Only when signs line up, and always with the reason.
struct Notice: Equatable {
    struct Reason: Equatable, Identifiable { var sign: Sign; var text: String; var id: String { sign.rawValue } }
    var at: Date
    var reasons: [Reason]
    var about: String?

    /// Discreet: no names, no feelings.
    static let lockScreen = "I'm here if you want me."
    static let rest: TimeInterval = 20 * 3600

    /// What just arrived, weighed against what usually matters. nil means stay quiet, which is the usual answer.
    /// `misses` counts the "Not this time" taps for each sign: after one it needs more company, after two it no longer counts.
    static func check(messages: [Message], pulse: [Pulse], signals: Signals, now: Date, misses: [String: Int] = [:], last: Date? = nil) -> Notice? {
        if let last, now.timeIntervalSince(last) < rest { return nil }
        let c = Week.calendar, recent = messages.filter { $0.at <= now && now.timeIntervalSince($0.at) < 45 * 60 }, hour = c.component(.hour, from: now)
        // Nobody is woken up for this. Late at night it speaks only to someone who is already up and typing.
        if hour >= 23 || hour < 8, !recent.contains(where: { $0.fromMe && now.timeIntervalSince($0.at) < 20 * 60 }) { return nil }

        let apart = signals.people.filter { $0.relation.lowercased().hasPrefix("ex") }.map(\.name)
        var found: [Reason] = [], about: String?
        if let m = recent.last(where: { m in m.fromMe && apart.contains(m.chat) && { let h = c.component(.hour, from: m.at); return h >= 21 || h < 5 }() }) {
            found.append(.init(sign: .lateText, text: "You just texted \(m.chat)")); about = m.chat
        }
        if let (m, who) = recent.reversed().lazy.compactMap({ m in apart.first { !m.fromMe && m.chat != $0 && Self.names($0, in: m.text) }.map { (m, $0) } }).first {
            found.append(.init(sign: .mention, text: "\(who) came up in \(m.chat)")); about = about ?? who
        }
        if let p = pulse.last(where: { $0.at <= now && now.timeIntervalSince($0.at) < 15 * 60 }), !p.moving, Double(p.rate) >= Double(p.usual) * 1.3 {
            found.append(.init(sign: .heart, text: "Your heart is at \(p.rate). It's usually \(p.usual) when you're still"))
        }
        if let n = signals.sleep.max(by: { $0.day < $1.day }), n.hours < 5, n.day >= Week.day(now.addingTimeInterval(-2 * 86400)) { found.append(.init(sign: .shortNight, text: "You slept \(Int(n.hours))h \(String(format: "%02d", Int((n.hours * 60).rounded()) % 60))m last night")) }

        let counted = found.filter { misses[$0.sign.rawValue, default: 0] < 2 }
        let weight = counted.reduce(0.0) { $0 + (misses[$1.sign.rawValue, default: 0] == 1 ? 0.5 : 1) }
        return weight >= 2 ? Notice(at: now, reasons: counted, about: counted.contains { $0.sign.isEvent } ? about : nil) : nil
    }
    /// Whole words only: "same" is not Sam.
    private static func names(_ name: String, in text: String) -> Bool {
        text.range(of: "\\b\(NSRegularExpression.escapedPattern(for: name))\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }
}

extension Store {
    /// New messages and heart readings as they come in. Looked at here on the phone, and not kept.
    func arrived(messages: [Message] = [], pulse: [Pulse] = []) {
        guard insight != nil, !wantsSpace, stage != .safety else { return }
        guard let n = Notice.check(messages: connected.contains(.messages) ? messages : [], pulse: connected.contains(.health) ? pulse : [],
                                   signals: signals, now: now, misses: misses, last: lastNotice) else { return }
        notice = n; lastNotice = n.at
        notifier.reachOut()
        save()
    }
    /// "Not this time": it backs off from whatever set it off.
    func notThisTime() {
        guard let n = notice else { return }
        for r in (n.reasons.filter { $0.sign.isEvent }.isEmpty ? n.reasons : n.reasons.filter { $0.sign.isEvent }) { misses[r.sign.rawValue, default: 0] += 1 }
        notice = nil
        save()
    }
    /// They took it up, so it was right to ask.
    func wasRight() {
        for r in notice?.reasons ?? [] { misses[r.sign.rawValue] = nil }
        notice = nil
        save()
    }
    /// From the lock screen.
    func openNotice() {
        guard insight != nil else { return }
        tab = .today
        if stage != .home { go(.home) }
    }
}
