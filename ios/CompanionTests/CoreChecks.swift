import Foundation
#if canImport(XCTest)
import XCTest
@testable import Companion

final class CoreTests: XCTestCase {
    @MainActor func testCore() async throws {
        await CoreChecks.all()
        XCTAssertEqual(CoreChecks.failures, [])
    }
}
#endif

/// Plain checks, so the same file runs under XCTest and, without Xcode, from tools/test.sh.
@MainActor enum CoreChecks {
    static var failures: [String] = []
    static var count = 0
    static func check(_ ok: Bool, _ what: String) { count += 1; if !ok { failures.append(what); print("FAIL  \(what)") } }

    static func all() async {
        failures = []; count = 0
        dates(); sample(); chats(); zip(); fixtures(); answers(); nights(); notifications(); everyday(); notices(); launch()
        await story(); await fallback(); await realPerson(); await calmExits()
    }
    private static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, _ s: Int = 0) -> Date {
        Week.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }
    private static let sunday = date(2027, 1, 3)

    static func dates() {
        check(Week.sunday(after: date(2026, 12, 31, 10)) == sunday, "Thursday looks to Sunday")
        check(Week.sunday(after: date(2027, 1, 3, 17)) == sunday, "Sunday afternoon is still this Sunday")
        check(Week.sunday(after: date(2027, 1, 3, 23, 30)) == date(2027, 1, 10), "Late Sunday looks to the next one")
        check(Week.day(Week.at(sunday, -7, 24, 30)) == "2026-12-28", "After midnight is Monday's date")
        check(Week.day(SampleLife.thursday(realNow: date(2027, 1, 2, 9))) == "2026-12-31", "Sample now is Thursday")
    }

    static func sample() {
        for now in [date(2026, 12, 31, 10, 30), date(2027, 3, 11, 10, 30), date(2026, 10, 29, 10, 30)] {
            let life = SampleLife(now: now), s = life.everything, c = Week.calendar
            let tag = Week.day(now)
            check((170 ... 240).contains(s.messages.count), "\(tag): \(s.messages.count) messages")
            check(s.messages.map(\.at) == s.messages.map(\.at).sorted(), "\(tag): messages in order")
            check(Set(s.messages.map(\.id)).count == s.messages.count, "\(tag): unique ids")
            let two = life.messages(in: ["Sam", "Maya"])
            check(Set(two.map(\.chat)) == ["Sam", "Maya"] && two.count > s.messages.count && two.map(\.at) == two.map(\.at).sorted() && Set(two.map(\.id)).count == two.count, "\(tag): two chats, in order")
            check(s.sleep.count == 35 && s.sleep.last?.day == Week.day(Week.at(now, -1, 12)), "\(tag): 35 nights ending last night")
            let short = s.sleep.filter { $0.hours < 5 }
            let sundays = short.filter { c.component(.weekday, from: Week.date(day: $0.day)!) == 1 }
            check(sundays.count == 4 && short.count == 7 && short.last?.day == s.sleep.last?.day, "\(tag): four short Sundays, and other bad nights")
            // A text at 00:24 belongs to the night before.
            let late = s.messages.filter { $0.fromMe && $0.at > Week.at(life.sunday, -30, 0) }.filter { let h = c.component(.hour, from: $0.at); return h >= 23 || h < 4 }
            let nights = Set(late.map { Week.day($0.at.addingTimeInterval(-6 * 3600)) })
            check(nights == Set(sundays.map(\.day)), "\(tag): late texts fall on the short nights")
            check(late.contains { c.component(.weekday, from: $0.at) == 2 } && late.contains { c.component(.weekday, from: $0.at) == 1 }, "\(tag): some after midnight")
            check(s.journal.filter { c.component(.weekday, from: $0.at) == 1 }.count == 2, "\(tag): two Sunday entries")
            check(s.calendar.filter { $0.title == "Dinner with Sam" }.count == 5, "\(tag): dinners stop five weeks ago")
            check(!s.messages.contains { $0.at > now }, "\(tag): nothing from the future")
            let all = String(decoding: (try? JSONEncoder.companion.encode(s)) ?? Data(), as: UTF8.self).lowercased()
            check(!all.contains("pattern") && !all.contains("hardest"), "\(tag): the answer is not in the data")
        }
        let raw = String(decoding: (try? JSONEncoder.companion.encode([date(2026, 12, 28, 0, 24)])) ?? Data(), as: UTF8.self)
        check(raw.contains("2026-12-28T00:24:00"), "dates keep the phone's offset")
    }

    static func chats() {
        check(Words.list([]) == "" && Words.list(["Sam"]) == "Sam" && Words.list(["Sam", "Maya", "Mom"]) == "Sam, Maya and Mom", "names read as a list")
        let now = date(2026, 12, 31, 12)
        let iphone = "[12/20/26, 11:41:03\u{202F}PM] Sam: \u{200E}Messages and calls are end-to-end encrypted.\n[12/20/26, 11:41:03\u{202F}PM] Riya: made the sauce\nand there is so much: of it\n\u{200E}[12/21/26, 12:05:44\u{202F}AM] Sam: \u{200E}image omitted\n[12/21/26, 12:06:00\u{202F}AM] Sam: freeze some?"
        if let r = try? ChatImport.parse(iphone, fileName: "WhatsApp Chat - Sam", me: "Riya", now: now) {
            check(r.chat == "Sam" && r.messages.count == 2, "iPhone export: \(r.messages.count) messages")
            check(r.messages.first?.at == date(2026, 12, 20, 23, 41, 3) && r.messages.first?.fromMe == true, "iPhone export: PM and author")
            check(r.messages.first?.text == "made the sauce\nand there is so much: of it", "iPhone export: second line kept")
            check(r.messages.last?.at == date(2026, 12, 21, 0, 6), "iPhone export: 12 AM is midnight")
        } else { check(false, "iPhone export parses") }

        let android = "20/12/2026, 23:41 - Messages and calls are end-to-end encrypted. Tap to learn more.\n20/12/2026, 23:41 - Riya T: are you awake\n21/12/2026, 08:02 - Sam: <Media omitted>\n21/12/2026, 08:03 - Sam: just now: yes"
        if let r = try? ChatImport.parse(android, fileName: "WhatsApp Chat with Sam", me: "", now: now) {
            check(r.messages.count == 2 && r.messages[0].fromMe && !r.messages[1].fromMe, "Android export: me found from the file name")
            check(r.messages.last?.at == date(2026, 12, 21, 8, 3) && r.messages.last?.text == "just now: yes", "Android export: day first")
        } else { check(false, "Android export parses") }

        let unclear = "9/11/26, 10:00 - Riya: a\n10/11/26, 10:00 - Sam: b\n11/11/26, 10:00 - Riya: c"
        let days = (try? ChatImport.parse(unclear, me: "riya", now: now))?.messages.map { Week.day($0.at) }
        check(days == ["2026-11-09", "2026-11-10", "2026-11-11"], "Unclear dates: the order that isn't in the future wins")
        let german = "20.12.26, 23:41 - Riya: hallo\n21.12.26, 00:10 - Sam: hi"
        check((try? ChatImport.parse(german, me: "Riya", now: now))?.messages.count == 2, "Dotted dates")
        do { _ = try ChatImport.parse("shopping: milk", me: "Riya", now: now); check(false, "Not a chat is refused") } catch { check(error.localizedDescription.contains("WhatsApp"), "Not a chat is explained") }
        do { _ = try ChatImport.parse(android, me: "Priya", now: now); check(false, "Unknown me is refused") } catch { check(error.localizedDescription.contains("Riya T"), "Unknown me is explained") }
    }

    static func zip() {
        // "_chat.txt" holding "hello hello hello hello", deflated, as made by `zip`.
        guard let data = Data(base64Encoded: zipped), let out = Zip.firstText(in: data) else { check(false, "Zip opens"); return }
        check(String(decoding: out, as: UTF8.self) == "hello hello hello hello", "Zip contents")
        check(Zip.firstText(in: data.prefix(40)) == nil && Zip.firstText(in: Data([0x50, 0x4B])) == nil, "Broken zip is refused")
    }
    private static let zipped = "UEsDBBQAAAAIAINan13jUT2NCgAAABcAAAAJAAAAX2NoYXQudHh0y0jNyclXyEAnAVBLAQIeAxQAAAAIAINan13jUT2NCgAAABcAAAAJAAAAAAAAAAEAAACkgQAAAABfY2hhdC50eHRQSwUGAAAAAAEAAQA3AAAAMQAAAAAA"

    static func fixtures() {
        for (name, target) in [("understand", sunday), ("plan", sunday), ("talk", sunday), ("understand", date(2027, 3, 14)), ("plan", date(2027, 7, 4))] {
            let e = RecordedAgent.events(name, target: target)
            check(e.last?.type == "done" && e.count > 2, "\(name) fixture reads")
            if let i = e.compactMap(\.insight).last {
                let days = i.evidence.flatMap(\.days).compactMap(Week.date(day:))
                check(i.evidence.count >= 3 && !days.isEmpty && days.allSatisfy { $0 < target }, "\(name): evidence is in the past")
                let life = SampleLife(now: Week.at(target, -3, 10)).everything
                for q in i.evidence.compactMap(\.quote) { check(life.messages.contains { $0.text.contains(q) } || life.journal.contains { $0.text.contains(q) }, "quote is really theirs: \(q)") }
            }
            if let p = e.compactMap(\.plan).last {
                check(p.day == Week.day(target), "plan is for the coming Sunday, got \(p.day)")
                check(p.items.allSatisfy { Week.day($0.at) == p.day }, "plan items on the day")
                check(Week.calendar.component(.hour, from: p.items.first { $0.kind == "meal" }!.at) == 19, "dinner stays at 7 across daylight saving")
                check(p.items.contains { $0.status == "askFirst" } && p.message?.text.contains("?") == true, "Maya is asked, not assumed")
            }
        }
        check(RecordedAgent.shifted("x 2027-01-03T17:03:00.5+00:00 12345-01-01", to: date(2027, 1, 10)).hasPrefix("x 2027-01-10T17:03:0"), "shift with fractions")
    }

    static func answers() {
        check(Answer.isYes("Yes!! I'm free, and I've missed you") == true, "yes")
        check(Answer.isYes("I\u{2019}d love to, can\u{2019}t wait") == true, "can't wait is a yes")
        check(Answer.isYes("Ugh I can't, sorry! Another time?") == false, "can't is a no")
        check(Answer.isYes("who is this") == nil, "unclear stays open")
        check(SafetyWords.found(in: "i don\u{2019}t want to be here anymore") && SafetyWords.found(in: "thinking about suicide"), "danger is seen")
        check(!SafetyWords.found(in: "this deadline is killing me and i want to live by the sea"), "ordinary words are not danger")
    }

    static func nights() {
        let n = RealSources.nights([(date(2026, 12, 28, 0, 30), date(2026, 12, 28, 4)), (date(2026, 12, 28, 1), date(2026, 12, 28, 4, 30)), (date(2026, 12, 28, 23), date(2026, 12, 29, 6))])
        check(n == [SleepNight(day: "2026-12-27", hours: 4), SleepNight(day: "2026-12-28", hours: 7)], "sleep nights: \(n)")
    }

    static func notifications() {
        let now = date(2026, 12, 31, 10)
        func fire(_ d: Date, last: Date? = nil, demo: Double? = nil, at: Date? = nil) -> Date? { Notifier.fireDate(d, now: at ?? now, last: last, demoAfter: demo) }
        check(fire(date(2026, 12, 31, 18)) == date(2026, 12, 31, 18), "fires when planned")
        check(fire(date(2026, 12, 31, 23, 5)) == nil, "nothing after 11 PM")
        check(fire(date(2026, 12, 31, 22), at: date(2026, 12, 31, 23, 30)) == nil, "late plans stay quiet")
        check(fire(date(2026, 12, 31, 18), last: date(2026, 12, 31, 9)) == nil, "ideas are announced once a day")
        check(fire(date(2026, 12, 31, 18), last: date(2026, 12, 31, 17)) != nil, "rescheduling the pending one is fine")
        check(fire(date(2026, 12, 29, 18)) == nil, "old plans are not announced")
        check(fire(now, demo: 5) == now.addingTimeInterval(5), "demo delay")

        func item(_ id: String, _ h: Int, _ m: Int = 0, _ status: String? = nil) -> PlanItem {
            PlanItem(id: id, at: date(2027, 1, 3, h, m), kind: "walk", title: id, detail: "", placeId: nil, status: status)
        }
        func around(_ items: [PlanItem], now: Date? = nil) -> [Notifier.Moment] {
            guard var p = RecordedAgent.events("plan", target: date(2027, 1, 3)).compactMap(\.plan).last else { return [] }
            p.items = items
            return Notifier.moments(p, picked: Set(items.map(\.id)), now: now ?? date(2026, 12, 31, 10))
        }
        let evening = around([item("walk", 16), item("dinner", 19, 0, "confirmed")])
        check(evening.map(\.at) == [date(2027, 1, 3, 15, 30), date(2027, 1, 3, 18, 30), date(2027, 1, 3, 21)], "before each choice, and after: \(evening.map(\.at))")
        check(evening.map(\.open) == [.plan, .plan, .checkin], "the last one opens the check-in")
        check(around([item("walk", 16), item("dinner", 19, 0, "asked")]).map(\.at) == [date(2027, 1, 3, 15, 30), date(2027, 1, 3, 18)], "no nudge for a friend who hasn't answered")
        check(around([item("music", 22)]).last?.at == date(2027, 1, 3, 22, 30), "the check-in is never late")
        check(around([item("a", 17), item("b", 17, 20)]).count == 2, "never two close together")
        check(around([item("walk", 16)], now: date(2027, 1, 3, 17)).map(\.open) == [.checkin], "past nudges are dropped")
        check(around([]).isEmpty, "nothing chosen, nothing sent")
        check(Words.toYou("Sunday evenings look like Riya's hardest stretch", name: "Riya") == "Sunday evenings look like your hardest stretch", "speaks to the person")
        check(Words.spoken("I moved the walk to 16:00 so it ends by 17:30.") == "I moved the walk to 4 PM so it ends by 5:30 PM.", "plain clock times")
        check(Words.spoken("free for a call at 7:30 PM on Sunday, 2027-01-03?") == "free for a call at 7:30 PM on Sunday?", "no computer dates")
        check(Words.spoken("Dinner at 7 PM, 10:45 AM brunch") == "Dinner at 7 PM, 10:45 AM brunch", "leaves good times alone")
        var a = Signals(), b = Signals()
        a.notes = [JournalEntry(id: "told-first", at: now, text: "x")]; b.notes = [JournalEntry(id: "told-first", at: now.addingTimeInterval(9), text: "x")]
        check(a.ignoringTimes == b.ignoringTimes, "the clock alone is not a change")
        check(Words.toYou("Sunday's hard", name: "") == "Sunday's hard", "no name, no change")
    }

    static func everyday() {
        var o = Launch(); o.fixedNow = date(2027, 1, 1, 2, 7)
        let s = Store.sample(.home, options: o)
        check(s.rightNow == [.recall, .write, .breathe], "2 AM: nobody is sent out or asked to wake a friend")
        s.keepMoment("I can't sleep"); s.tried(.breathe, helped: false)
        check(s.note?.text == "I can't sleep" && s.moments.count == 1 && s.rightNow.last == .breathe, "what didn't help goes last")
        s.tried(.write, helped: true)
        check(s.helpedBefore(.write) && !s.helpedBefore(.breathe) && s.note?.text == "I can't sleep", "what helped is remembered")
        o.fixedNow = date(2026, 12, 31, 14)
        let day = Store.sample(.home, options: o)
        check(day.rightNow.contains(.reach) && day.rightNow.contains(.outside) && day.someone?.name == "Maya", "by day: outside, and someone easy to be around")
        check(day.rightNow.first == .recall && day.rightNow.last == .breathe, "their own good days first, breathing last")
        check(day.goodDays.count == 4 && !day.goodDays.contains { $0.text.contains("Sam") }, "good days are theirs, and none is about Sam")
        let need = HelpNeed.all
        check(Set(need.map(\.id)).count == need.count && need.allSatisfy { !$0.title.contains("Maya") && !$0.title.contains("Thai") }, "what helps starts general")
        let none = need.flatMap { $0.options(Signals()) }
        check(!none.contains { $0.kind == "person" || $0.kind == "place" || $0.kind == "music" }, "names come only from what they connected")
        let food = need.first { $0.id == "food" }!.options(day.signals)
        check(food.first?.detail == "Little Lime Thai is 3 minutes away", "a favorite food finds the place nearby")
    }

    static func notices() {
        let now = date(2027, 1, 1, 2, 7), life = SampleLife(now: now), m = life.moment
        var s = life.everything
        func ask(_ messages: [Message], _ pulse: [Pulse], at: Date? = nil, misses: [String: Int] = [:], last: Date? = nil) -> [Sign]? {
            Notice.check(messages: messages, pulse: pulse, signals: s, now: at ?? now, misses: misses, last: last)?.reasons.map(\.sign)
        }
        check(ask(m.messages, m.pulse) == [.mention, .heart, .shortNight], "a name in the group, a fast heart and a short night line up")
        check(ask(m.messages.filter { !$0.fromMe }, m.pulse) == nil, "at 2 AM it never wakes someone who isn't up")
        check(ask([], m.pulse) == nil, "and a fast heart at 2 AM alone stays quiet")
        check(ask(m.messages, m.pulse, last: now.addingTimeInterval(-3600)) == nil, "never twice in a day")
        check(ask(m.messages, m.pulse, misses: ["mention": 1]) != nil, "after one \"not this time\" it takes three signs")
        s.sleep = s.sleep.map { SleepNight(day: $0.day, hours: 7) }
        check(ask(m.messages, []) == nil, "one sign alone stays quiet")
        check(ask(m.messages, m.pulse) == [.mention, .heart], "two signs are enough")
        check(ask(m.messages, m.pulse, misses: ["mention": 1]) == nil, "after one \"not this time\" two are not")
        check(ask(m.messages, m.pulse.map { var p = $0; p.moving = true; return p }) == nil, "a fast heart on a walk means nothing")
        let same = m.messages.map { var x = $0; x.text = x.text.replacingOccurrences(of: "Sam is", with: "the same people are"); return x }
        check(ask(same, m.pulse) == nil, "\"same\" is not Sam")
        let text = [Message(id: "t", at: now.addingTimeInterval(-60), chat: "Sam", fromMe: true, text: "you up?")]
        check(ask(text, m.pulse) == [.lateText, .heart], "a late text to Sam counts")
        check(!["Sam", "sad", "heart", "hard"].contains { Notice.lockScreen.contains($0) }, "the lock screen gives nothing away")
        var o = Launch(); o.fixedNow = now
        let st = Store.sample(.home, options: o)
        st.arrived(messages: m.messages, pulse: m.pulse)
        check(st.notice?.about == "Sam", "the store reaches out")
        st.notThisTime()
        check(st.notice == nil && st.misses == ["mention": 1], "waving it off is remembered, for what set it off")
        st.arrived(messages: m.messages, pulse: m.pulse)
        check(st.notice == nil, "and it does not ask again that day")
    }

    static func launch() {
        let l = Launch(["app", "-stage", "plan", "-now", "2027-01-03T17:00:00-08:00", "-useSample", "NO", "-demoNotify", "4", "-autoplay", "-pace", "1.5", "-offline"])
        check(l.stage == .plan && l.fixedNow != nil && !l.useSample && l.demoNotify == 4 && l.autoplay && l.pace == 1.5 && l.offline, "launch arguments")
        check(Launch(["app"]).useSample && Launch(["app"]).stage == nil, "launch defaults")
    }

    // MARK: Whole flows

    private static func options(_ extra: [String] = []) -> Launch { Launch(["app", "-now", "2026-12-31T10:30:00"] + extra) }

    static func walkThrough(_ s: Store, live: Bool) async {
        let tag = live ? "live" : "recorded"
        s.name = "Riya"; s.topic = "A breakup"
        await s.begin()
        check(s.stage == .connect, "\(tag): connect")
        await s.importChats(["Sam", "Maya"])
        for k in SourceKind.allCases { await s.connect(k) }
        check(Set(s.signals.messages.map(\.chat)) == ["Sam", "Maya"] && s.chats == ["Sam", "Maya"], "\(tag): two chats connected")
        check(s.connected.count == 7 && s.signals.sleep.count == 35, "\(tag): everything connected")
        s.setHelps(SampleLife(now: s.now).helps)
        async let once: Void = s.read()
        async let twice: Void = s.read()
        _ = await (once, twice)
        check(s.insight != nil && !s.steps.isEmpty && s.stage == .insight && !s.working, "\(tag): insight (\(s.problem ?? "ok"))")
        check(Set(s.steps.map(\.id)).count == s.steps.count, "\(tag): two reads became one")
        check(s.insight?.weekday == 1, "\(tag): found Sunday, said \(s.insight?.headline ?? "nothing")")
        await s.confirmInsight()
        check(s.stage == .home && s.plan != nil && !s.working, "\(tag): plan (\(s.problem ?? "ok"))")
        s.openPlan()
        check(s.stage == .plan, "\(tag): plan opens")
        check(s.plan?.items.contains { $0.status == "askFirst" } == true, "\(tag): someone to ask")
        if let m = s.plan?.message {
            await s.sendMessage(m.text)
            check(s.messageStatus == .replied && s.reply != nil, "\(tag): reply")
            check(s.plan?.items.contains { $0.status == "confirmed" || $0.status == "declined" } == true, "\(tag): answer lands on the plan, reply was \(s.reply ?? "none")")
        }
        await s.confirmPicks()
        check(s.stage == .plan && s.picksSent?.picked == s.picked && !s.picked.isEmpty, "\(tag): picks sent before the day")
        await s.acceptPlan()
        check(s.stage == .walk, "\(tag): walk")
        s.go(.checkin)
        await s.checkin("better")
        check(s.stage == .learned && !s.learned.isEmpty, "\(tag): learned (\(s.problem ?? "ok"))")
        let copy = await s.keepsake()
        check(copy?.markdown.isEmpty == false, "\(tag): keepsake")
        await s.loadMemories()
        check(!s.memories.isEmpty, "\(tag): memories")
        if let m = s.memories.first(where: { $0.kind == "source" }) ?? s.memories.first {
            await s.forget(m)
            await s.loadMemories()
            check(!s.memories.contains { $0.id == m.id } && s.plan == nil, "\(tag): forgotten stays forgotten")
        }
        check(s.offline == !live, "\(tag): offline flag is honest")
        UserDefaults.standard.set("555", forKey: "trustedPhone")
        await s.forgetEverything()
        check(UserDefaults.standard.string(forKey: "trustedPhone") == nil, "\(tag): the trusted number is gone")
        check(s.stage == .welcome && s.insight == nil && s.signals == Signals() && s.problem == nil, "\(tag): everything forgotten (\(s.problem ?? "ok"))")
    }

    static func story() async {
        await walkThrough(Store(agent: RecordedAgent(target: sunday, pace: 0), options: options(), pace: 0), live: false)
    }

    /// A dead address in the middle of the sample story continues from the recording, and says so.
    static func fallback() async {
        let dead = LiveAgent(AgentAddress(base: URL(string: "http://127.0.0.1:9")!, key: "test"))
        let s = Store(agent: dead, options: options(), pace: 0)
        await s.begin()
        await s.importChats(["Sam"])
        await s.read()
        check(s.offline && s.insight != nil && s.stage == .insight, "unreachable: recording takes over")
        check(s.insight?.evidence.allSatisfy { $0.source == "messages" } == true && s.insight?.confidence == "low", "unreachable: only what was shared, less sure")
        await s.correctInsight("It's more the mornings")
        check(s.insight?.why.contains("mornings") == true && !s.working, "correction kept")
    }

    /// Riya's recording must never be shown as a real person's life.
    static func realPerson() async {
        let s = Store(agent: NoAgent(), options: options(["-useSample", "NO"]))
        s.name = "Ana"
        await s.begin()
        s.signals.messages = [Message(id: "1", at: Date(), chat: "X", fromMe: true, text: "hi")]
        await s.read()
        check(s.insight == nil && !s.offline && s.problem != nil && !s.working && s.stage == .reading, "real person: a plain problem, no recording")
        s.plan = RecordedAgent.events("plan", target: sunday).compactMap(\.plan).last
        await s.sendMessage("Free on Sunday?")
        check(s.outgoing?.text == "Free on Sunday?" && s.messageStatus == .none, "real person: their own Messages app")
        s.messageComposed(sent: true)
        check(s.messageStatus == .sent && s.plan?.items.contains { $0.status == "asked" } == true, "real person: asked, not confirmed")
        s.recordAnswer(yes: false)
        check(s.plan?.items.contains { $0.status == "declined" } == true, "real person: declined")
    }

    static func calmExits() async {
        let s = Store(agent: RecordedAgent(target: sunday, pace: 0.3), options: options(), pace: 0.3)
        await s.begin(); await s.importChats(["Sam"])
        let reading = Task { await s.read() }
        try? await Task.sleep(for: .seconds(0.6))
        s.showSafety("Please call 988.")
        await reading.value
        check(s.stage == .safety && !s.working && s.talk == .idle, "safety stops everything")
        s.go(.home)
        s.plan = RecordedAgent.events("plan", target: sunday).compactMap(\.plan).last
        await s.giveMeSpace()
        check(s.wantsSpace && s.picked.isEmpty, "space")
        await s.stopTalking()
        check(s.talk == .idle, "stop without start")
        await s.say("i want to die")
        check(s.stage == .safety, "typed danger shows safety")
    }
}
