import SwiftUI

// Everything a screen may ask for. Signatures are fixed; the core owner implements them.
//
// Long work belongs to the store, not to the view that asked: a screen may leave without breaking it.
// When something fails, `problem` says so in plain words and `working` is false. Calling the same action again retries.
extension Store {
    // MARK: Setup

    /// Welcome finished: start the session.
    func begin() async {
        problem = nil
        voice.stopPlaying()
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty, sampleMode { name = "Riya" }
        startSetup()                    // wakes the Sprite while the person looks around
        go(.connect)
    }

    /// Asks for the real permission, or loads the sample. Fills `signals`.
    func connect(_ kind: SourceKind) async {
        guard !connected.contains(kind) else { return }
        problem = nil
        if sampleMode {
            if kind == .messages { await importChats(["Sam"]); return }
            try? await Task.sleep(for: .seconds(0.45))
            let life = SampleLife(now: now)
            switch kind {
            case .messages: break
            case .journal: signals.journal = life.journal
            case .notes: signals.notes = life.notes
            case .health: signals.sleep = life.sleep
            case .calendar: signals.calendar = life.calendar
            case .music: signals.playlists = life.playlists
            case .location: signals.places = life.places
            }
            signals.people = life.people
            connected.insert(kind)
            return
        }
        do {
            switch kind {
            case .health: signals.sleep = try await RealSources.sleep(now: now)
            case .calendar: signals.calendar = try await RealSources.calendar(now: now)
            case .location:
                let found = try await RealSources.places()
                signals.places = found.places
                (agent as? LiveAgent)?.setLocation(lat: found.lat, lon: found.lon)
            case .messages: throw AgentFailure.said("Export one WhatsApp chat, then choose the file here.")
            case .journal, .notes: throw AgentFailure.said("iPhone doesn't let apps read your notes or journal. You can tell me things by talking instead.")
            case .music: throw AgentFailure.said("Music isn't ready yet. Everything else works without it.")
            }
            connected.insert(kind)
        } catch { problem = plain(error) }
    }

    /// Sample chats: "Sam", "Maya", "Mom", "Friends group".
    func importChats(_ names: [String]) async {
        problem = nil
        try? await Task.sleep(for: .seconds(0.6))
        let life = SampleLife(now: now)
        signals.messages = life.messages(in: names)
        signals.people = life.people
        chats = names
        connected.insert(.messages)
    }

    /// Real WhatsApp exports, .txt or .zip, one per chat.
    func importChatFiles(_ urls: [URL]) async {
        problem = nil
        let me = name, now = Date()
        do {
            let all = try await Task.detached { try urls.map { try ChatImport.load($0, me: me, now: now) } }.value.filter { !$0.messages.isEmpty }
            guard !all.isEmpty else { throw AgentFailure.said("There's nothing from the last four months there, so I can't learn from it.") }
            // Each file numbers its own messages, so ids carry the chat's place too.
            signals.messages = all.enumerated().flatMap { i, r in
                r.messages.map { m in var m = m; if all.count > 1 { m.id = "\(i + 1)-\(m.id)" }; return m }
            }.sorted { $0.at < $1.at }
            chats = all.map(\.chat)
            connected.insert(.messages)
        } catch { problem = plain(error) }
    }

    func setHelps(_ helps: [Help]) {
        signals.helps = helps
        guard !sampleMode else { return }
        // Someone they named as a help is someone they trust.
        for h in helps where h.kind == "person" && h.id != "person" && !signals.people.contains(where: { $0.name == h.title }) {
            signals.people.append(Person(id: h.id, name: h.title, relation: "friend", trusted: true, lastSeen: nil))
        }
    }

    // MARK: Understanding

    /// Sends signals and streams what the agent does. Ends on `.insight`.
    func read() async {
        if stage != .reading { go(.reading) }
        await perform("read") { [self] in
            steps = []; insight = nil
            let ok = await stream({ $0.understand() }, needs: { self.insight != nil })
            guard ok, !Task.isCancelled else { return }
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled, stage == .reading { go(.insight) }
        }
    }

    /// "That's right": home at once, then a plan and its notification in the background.
    func confirmInsight() async {
        problem = nil
        if let insight {
            let client = client
            confirming = Task { do { for try await _ in client.feedback(insightId: insight.id, right: true, text: nil) {} } catch {} }
        }
        go(.home)
        await preparePlan()
    }

    /// "Not quite": streams a revised insight.
    func correctInsight(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let insight else { return }
        if SafetyWords.found(in: text) { showSafety(nil); return }
        await perform("correct") { [self] in
            steps = []
            await stream { $0.feedback(insightId: insight.id, right: false, text: text) }
        }
    }

    // MARK: The plan

    /// Uses the plan the Sprite prepared by itself, or streams a new one.
    func preparePlan() async {
        guard plan == nil else { return }
        await perform("plan") { [self] in
            steps = []
            await confirming?.value
            guard !Task.isCancelled else { return }
            if await adoptLatestPlan() { return }
            planPreparedBy = nil
            let ok = await stream({ $0.makePlan() }, needs: { self.plan != nil })
            if ok, planPreparedBy == nil { planPreparedBy = offline ? "recording" : "app" }
        }
    }

    /// The app came back to the front: pick up anything the Sprite prepared meanwhile.
    func refresh() async {
        guard stage == .home, job == nil, insight != nil, !offline else { return }
        _ = await adoptLatestPlan()
    }

    private func adoptLatestPlan() async -> Bool {
        guard !offline, let latest = try? await agent.latestPlan(), let p = latest.plan, !Task.isCancelled,
              p.day >= Week.day(now), p.id != plan?.id, messageStatus == .none, picked.isEmpty else { return false }
        setPlan(p)
        planPreparedBy = latest.preparedBy
        return true
    }

    func sendMessage(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let plan, var draft = plan.message, !text.isEmpty, messageStatus == .none || messageStatus == .skipped else { return }
        problem = nil
        draft.text = text
        guard sampleMode else {
            // A real person gets a real text, from this phone, sent by its owner.
            outgoing = draft
            return
        }
        messageStatus = .sending
        do {
            let result = try await withFallback { try await $0.sendMessage(planId: plan.id, text: text) }
            guard self.plan?.id == plan.id else { return }
            messageStatus = .sent
            mark(draft.to, "asked")
            guard let answer = result.reply, !answer.isEmpty else { return }
            try? await Task.sleep(for: .seconds(2.2))
            guard self.plan?.id == plan.id, messageStatus == .sent else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                reply = answer
                messageStatus = .replied
                if let yes = Answer.isYes(answer) { mark(draft.to, yes ? "confirmed" : "declined") }
            }
            save()
        } catch {
            messageStatus = .none
            problem = plain(error)
        }
    }

    /// Messages closed. RootView calls this with what happened.
    func messageComposed(sent: Bool) {
        let to = outgoing?.to
        outgoing = nil
        guard sent, let to else { return }
        messageStatus = .sent
        mark(to, "asked")
        save()
    }
    /// For a real text: we can't see the answer, so the person tells us.
    func recordAnswer(yes: Bool) {
        guard let to = plan?.message?.to else { return }
        messageStatus = .replied
        mark(to, yes ? "confirmed" : "declined")
        save()
    }

    func skipMessage() { messageStatus = .skipped; save() }

    /// Moves the item about `person` along: askFirst, asked, confirmed or declined.
    func mark(_ person: String, _ status: String) {
        guard var p = plan else { return }
        let open = p.items.indices.filter { ["askFirst", "asked"].contains(p.items[$0].status ?? "") }
        guard let i = open.first(where: { p.items[$0].title.contains(person) || p.items[$0].detail.contains(person) }) ?? open.first else { return }
        p.items[i].status = status
        switch status {
        case "asked": p.items[i].detail = "Asked. Waiting to hear back"
        case "confirmed":
            p.items[i].detail = "\(person) said yes"
            let title = p.items[i].title
            if title.hasPrefix("Ask \(person) to ") {
                let ask = String(title.dropFirst("Ask \(person) to ".count))
                // "call you Sunday night" is just "Call" once it's settled, the same way the agent says it.
                let what = ask.range(of: #"\b(dinner|lunch|brunch|breakfast|coffee|walk|call)\b"#, options: [.regularExpression, .caseInsensitive]).map { String(ask[$0]) } ?? ask
                p.items[i].title = what.prefix(1).uppercased() + what.dropFirst() + " with \(person)"
            }
        case "declined": p.items[i].detail = "\(person) can't this time"
        default: break
        }
        plan = p
        if picksSent != nil { stayClose() }
    }

    /// Lines up the nudges and the check-in around what they chose.
    private func stayClose() {
        guard let plan, !wantsSpace, feeling == nil else { return notifier.cancelMoments() }
        notifier.follow(plan, picked: picked)
    }

    /// The person settled on their picks, usually days ahead. Tells the agent. Safe to call twice.
    func confirmPicks() async {
        guard let plan else { return }
        wantsSpace = false
        if picked.isEmpty { picked = Set(plan.items.map(\.id)) }
        save()
        stayClose()
        let chosen = picked
        guard picksSent?.plan != plan.id || picksSent?.picked != chosen else { return }
        do {
            try await client.choose(planId: plan.id, picked: plan.items.map(\.id).filter(chosen.contains), space: false)
            picksSent = (plan.id, chosen)
        } catch {}      // acceptPlan tries again
    }

    /// Where the evening starts: the first chosen idea that has a place.
    var firstPlace: Place? {
        guard let plan else { return nil }
        let chosen = plan.items.filter { picked.isEmpty || picked.contains($0.id) }.sorted { $0.at < $1.at }
        for id in chosen.compactMap(\.placeId) {
            if let p = signals.places.first(where: { $0.id == id }) ?? (plan.place?.id == id ? plan.place : nil) { return p }
        }
        return plan.place
    }

    /// Starting the walk. Picks go out here only if they changed or never arrived.
    func acceptPlan() async {
        guard plan != nil else { return }
        go(.walk)
        await confirmPicks()
    }

    /// Quiet for the night. The phone goes quiet even if the agent can't be told.
    func giveMeSpace() async {
        wantsSpace = true
        picked = []
        picksSent = nil
        notifier.cancel()
        save()
        guard let plan else { return }
        try? await client.choose(planId: plan.id, picked: [], space: true)
    }

    // MARK: After

    /// Better or same ends on `.learned`. Harder stays, so people come first; the screen moves on when the person does.
    func checkin(_ feeling: String) async {
        self.feeling = feeling
        problem = nil
        notifier.cancelMoments()      // they just told us
        await perform("checkin") { [self] in
            guard let plan else { go(.learned); return }
            do {
                let result = try await withFallback { try await $0.checkin(planId: plan.id, feeling: feeling) }
                guard !Task.isCancelled else { return }
                learned = result
                memories = []
                if feeling != "harder", stage == .checkin { go(.learned) }
                save()
            } catch { if !Task.isCancelled { problem = plain(error) } }
        }
    }

    func loadMemories() async {
        problem = nil
        do {
            memories = try await withFallback { try await $0.memories() }.map { var m = $0; if m.kind == "pattern" { m.title = Words.toYou(m.title, name: name) }; return m }
        } catch { problem = plain(error) }
    }

    func forget(_ memory: Memory) async {
        problem = nil
        let before = memories
        withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { memories.removeAll { $0.id == memory.id } }
        do {
            try await client.forget(memory.id)
            learned.removeAll { $0.id == memory.id }
            dropLocally(memory)
            save()
        } catch {
            memories = before
            problem = "I couldn't delete that just now, so it's still here. Try again in a moment."
        }
    }

    /// Everything on this phone that came from a forgotten memory goes too, so it can never be sent again.
    private func dropLocally(_ m: Memory) {
        // Ids look like "source:sleep" or "helps:abc".
        let ref = m.id.split(separator: ":", maxSplits: 1).last.map(String.init) ?? m.id
        var planGone = false, resend = false
        // Their own spoken words, wherever this phone still holds them.
        if !told.isEmpty, (m.title + m.detail).contains(told) || ref.hasSuffix("notes") { told = ""; resend = true }
        moments.removeAll { !$0.text.isEmpty && (m.title + m.detail).contains($0.text) }
        switch m.kind {
        case "pattern": insight = nil; planGone = true
        case "source":
            let name = ref.replacingOccurrences(of: "source-", with: "")
            guard let kind = SourceKind.allCases.first(where: { $0.rawValue == name || $0.signalName == name }) else { break }
            signals.remove(kind); connected.remove(kind)
            if kind == .messages { chats = [] }
            if insight?.evidence.contains(where: { [kind.rawValue, kind.signalName].contains($0.source) }) == true { insight = nil }
            planGone = true
        case "person":
            guard let person = signals.people.first(where: { $0.id == ref }) else { break }
            signals.people.removeAll { $0.id == ref }
            signals.helps.removeAll { ($0.title + " " + $0.detail).contains(person.name) }
            planGone = true
        case "helps":
            let count = signals.helps.count
            signals.helps.removeAll { $0.id == ref }
            planGone = signals.helps.count != count
        default: break
        }
        if planGone, stage != .plan, stage != .walk {
            plan = nil; planPreparedBy = nil; picked = []; messageStatus = .none; reply = nil
            notifier.cancel()
        }
        signalsSent = resend ? nil : signals
        if insight == nil { Snapshot.delete() }
    }

    func forgetEverything() async {
        problem = nil
        cancelWork()
        do {
            // Even while showing the recording: if the Sprite holds anything, it has to go too.
            if let live = agent as? LiveAgent, live.sessionId != nil { try await live.forgetEverything() }
            try await recorded.forgetEverything()
        } catch {
            problem = "I couldn't reach the place your memories are kept, so nothing is deleted yet. Try again in a moment."
            return
        }
        notifier.clear()
        Snapshot.delete()
        // The trusted person's number, and anything else a screen kept.
        UserDefaults.standard.removeObject(forKey: "trustedPhone")
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        name = ""; topic = ""; told = ""; moments = []; notice = nil; misses = [:]; lastNotice = nil; connected = []; chats = []; signals = Signals(); steps = []; insight = nil; plan = nil
        planPreparedBy = nil; picked = []; wantsSpace = false; messageStatus = .none; reply = nil; memories = []; learned = []; feeling = nil
        heard = ""; said = ""; talk = .idle; setup = nil; signalsSent = nil; picksSent = nil; confirming = nil; outgoing = nil
        offline = agent is RecordedAgent
        go(.welcome)
    }

    func keepsake() async -> Keepsake? {
        guard let plan else { return nil }
        problem = nil
        do { return try await withFallback { try await $0.keepsake(planId: plan.id) } } catch { problem = plain(error); return nil }
    }

    /// The notification was tapped.
    func openPlan() {
        guard insight != nil || plan != nil else { return }
        go(.plan)
        if plan == nil { Task { await preparePlan() } }
    }

    /// From the evening's check-in message.
    func openCheckin() {
        guard plan != nil, feeling == nil else { return openPlan() }
        go(.checkin)
    }

    // MARK: Talking

    func startTalking() async {
        guard talk != .listening else { return }
        talkTask?.cancel()
        voice.stopPlaying()
        let id = UUID(); talkID = id
        problem = nil; heard = ""; said = ""
        talk = .listening
        if let clip = standIn {
            Task { await voice.speak("", clip: clip) { [weak self] in if self?.talkID == id, self?.talk == .listening { self?.level = $0 } } }
            return
        }
        let allowed = await voice.allowed()
        guard talkID == id, talk == .listening else { return }      // let go while the system was asking
        guard allowed else { talk = .denied; return }
        do {
            try voice.record(level: { [weak self] in self?.level = $0 }, interrupted: { [weak self] in
                guard let self, self.talk == .listening else { return }
                self.talk = .idle; self.level = 0
            })
        } catch { talk = .idle; problem = "The microphone isn't available right now. You can type instead." }
    }

    /// The clip given with `-sayClip`, for filming.
    private var standIn: Data? {
        #if DEBUG
        // Three clips, split by commas: the first hello, the voice note on Home, and everywhere else.
        options.sayClip.flatMap { let c = $0.split(separator: ","); return (stage == .welcome ? c.first : stage == .home ? c[c.count / 2] : c.last).flatMap { try? Data(contentsOf: URL(filePath: String($0))) } }
        #else
        nil
        #endif
    }

    /// Throws the recording away. Nothing is sent.
    func cancelTalking() {
        guard talk == .listening else { return }
        talkID = UUID(); level = 0; talk = .idle
        voice.stopPlaying(); _ = voice.finishRecording()
    }

    func stopTalking() async {
        guard talk == .listening else { return }
        level = 0
        if let clip = standIn { voice.stopPlaying(); await converse(audio: clip, text: nil); return }
        guard let clip = voice.finishRecording() else {     // a tap, or nothing recorded
            talk = .idle; talkID = UUID()
            return
        }
        await converse(audio: clip, text: nil)
    }

    func say(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if SafetyWords.found(in: text) { heard = text; showSafety(nil); return }
        voice.stopPlaying(); _ = voice.finishRecording()
        heard = text; said = ""; problem = nil
        await converse(audio: nil, text: text)
    }

    /// Sends words or a clip, follows the answer, and speaks it.
    func converse(audio: Data?, text: String?) async {
        talkTask?.cancel()
        let id = UUID(); talkID = id
        talk = .thinking
        // "night": late on Home, it only wants a short "I hear you". By day the agent may also change the plan.
        let hour = Week.calendar.component(.hour, from: now)
        let context = stage == .home && (hour >= 18 || hour < 5) ? "night" : stage.rawValue
        let task = Task { @MainActor [self] in
            @MainActor func run(_ client: AgentClient) async throws -> String? {
                var link: String?
                for try await e in client.talk(audio: audio, text: text, context: context) {
                    guard talkID == id, !Task.isCancelled else { return nil }
                    switch e.type {
                    case "heard":
                        heard = e.text ?? heard
                        if SafetyWords.found(in: heard) { showSafety(nil); return nil }
                    case "reply":
                        said = Words.spoken(e.text ?? ""); link = e.audioUrl
                        // In the middle of the day, "you don't have to sort it out tonight" sounds off.
                        if stage == .home, (5..<16).contains(hour) { said = said.replacingOccurrences(of: "tonight", with: "today") }
                    default: try handle(e)
                    }
                    if stage == .safety { return nil }
                }
                return link
            }
            var link: String?
            do {
                if !offline { try await ready() }
                link = try await run(client)
            } catch {
                guard talkID == id, !(error is CancellationError) else { return }
                if canFallBack(error) {
                    offline = true
                    link = try? await run(recorded)
                } else { problem = plain(error) }
            }
            guard talkID == id, !Task.isCancelled, stage != .safety else { return }
            if !said.isEmpty {
                talk = .speaking
                var clip: Data?
                if let link { clip = try? await client.audio(link) }
                guard talkID == id, !Task.isCancelled else { return }
                await voice.speak(said, clip: clip) { [weak self] in if self?.talkID == id { self?.level = $0 } }
            }
            guard talkID == id else { return }
            level = 0
            talk = .idle
        }
        talkTask = task
        await task.value
    }
}

// MARK: - Machinery

extension Store {
    /// Runs one named job. Asking for a job that is already running joins it.
    private func perform(_ name: String, _ work: @escaping @MainActor () async -> Void) async {
        if let job, job.name == name { await job.task.value; return }
        job?.task.cancel()
        let id = UUID()
        working = true
        let task = Task { @MainActor in
            await work()
            if self.job?.id == id { self.job = nil; self.working = false; self.save() }
        }
        job = Job(id: id, name: name, task: task)
        await task.value
    }
    func cancelWork() {
        job?.task.cancel(); job = nil; working = false
        talkTask?.cancel(); talkID = UUID(); talk = .idle; level = 0
        voice.stopPlaying(); _ = voice.finishRecording()
    }

    /// Follows a stream to its end. If the Sprite can't be reached, the sample story continues from the recording.
    @discardableResult
    private func stream(_ make: @escaping (AgentClient) -> AsyncThrowingStream<AgentEvent, Error>, needs: () -> Bool = { true }) async -> Bool {
        problem = nil
        @MainActor func follow(_ client: AgentClient) async throws {
            for try await e in make(client) {
                try Task.checkCancellation()
                try handle(e)
                if stage == .safety { return }
            }
            try Task.checkCancellation()
            if stage != .safety, !needs() { throw AgentFailure.said("I got lost in thought there. Want me to try again?") }
        }
        do {
            if !offline { try await ready() } else { try? await recorded.send(signals) }
            try await follow(client)
        } catch {
            if Task.isCancelled || error is CancellationError { return false }
            guard canFallBack(error) else { problem = plain(error); return false }
            offline = true
            steps = []
            try? await recorded.send(signals)
            do { try await follow(recorded) } catch {
                if !Task.isCancelled { problem = plain(error) }
                return false
            }
        }
        return stage != .safety
    }

    private func handle(_ e: AgentEvent) throws {
        switch e.type {
        case "step":
            guard let s = e.step else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) {
                if let i = steps.firstIndex(where: { $0.id == s.id }) { steps[i] = s } else { steps.append(s) }
            }
        case "insight": if var i = e.insight {
            i.headline = Words.toYou(i.headline, name: name); i.why = Words.toYou(i.why, name: name)
            withAnimation(.easeInOut(duration: 0.5)) { insight = i }
        }
        case "plan": if let p = e.plan { withAnimation(.easeInOut(duration: 0.5)) { setPlan(p) } }
        case "safety": showSafety(e.text)
        case "error": throw AgentFailure.said(e.message ?? "Something went wrong on my side. Try again in a moment.")
        default: break
        }
    }

    private func setPlan(_ plain: Plan) {
        var p = plain
        if let note = p.message { p.message = DraftMessage(to: note.to, text: Words.spoken(note.text)) }
        p.intro = Words.spoken(p.intro)
        for i in p.items.indices { p.items[i].title = Words.spoken(p.items[i].title); p.items[i].detail = Words.spoken(p.items[i].detail) }
        plan = p
        picked = picked.intersection(p.items.map(\.id))
        if !wantsSpace { notifier.schedule(p, demoAfter: options.demoNotify) }
        if picksSent != nil, !picked.isEmpty { stayClose() } else { notifier.cancelMoments() }
        save()
    }

    /// Possible danger: people first, everything else stops.
    func showSafety(_ text: String?) {
        cancelWork()
        notifier.cancel()
        go(.safety)
        said = text ?? ""
    }

    /// Wakes the Sprite and opens a session. For a real person this waits until `read`, when the location is known.
    func startSetup() {
        guard !offline, setup == nil else { return }
        let agent = agent, name = name, topic = topic, now = now, sample = sampleMode
        if sample { (agent as? LiveAgent)?.setLocation(lat: SampleLife.homeLat, lon: SampleLife.homeLon) }
        else { Task { _ = try? await agent.health() }; return }
        setup = Task { try await agent.startSession(name: name, topic: topic, now: now) }
    }
    /// They went back and picked something else, so the session has to start over with that.
    func setTopic(_ new: String) {
        guard new != topic else { return }
        topic = new; told = ""; heard = ""; said = ""; setup = nil
        if let live = agent as? LiveAgent, live.sessionId != nil {
            let old = live
            setup = Task { [name, now] in try? await old.forgetEverything(); try await old.startSession(name: name, topic: new, now: now) }
        }
    }
    /// Session open and the latest signals delivered.
    private func ready() async throws {
        if setup == nil {
            let agent = agent, name = name, topic = topic, now = now
            if sampleMode { (agent as? LiveAgent)?.setLocation(lat: SampleLife.homeLat, lon: SampleLife.homeLon) }
            if (agent as? LiveAgent)?.sessionId == nil { setup = Task { try await agent.startSession(name: name, topic: topic, now: now) } }
        }
        do { try await setup?.value } catch { setup = nil; throw error }
        // Nothing local after a relaunch: the Sprite already has it.
        guard signals != Signals() else { return }
        var sending = signals
        // What they told it at the start travels with everything else, so it can be used and deleted the same way.
        if !told.isEmpty { sending.notes.append(JournalEntry(id: "told-first", at: now, text: told)) }
        guard signalsSent.map({ $0.ignoringTimes != sending.ignoringTimes }) ?? true else { return }
        try await agent.send(sending)
        signalsSent = sending
    }

    private func withFallback<T>(_ work: (AgentClient) async throws -> T) async throws -> T {
        do {
            if !offline { try await ready() }
            return try await work(client)
        } catch {
            guard canFallBack(error) else { throw error }
            offline = true
            try? await recorded.send(signals)
            return try await work(recorded)
        }
    }
    /// The recording is Riya's story. It never stands in for a real person's.
    private func canFallBack(_ error: Error) -> Bool {
        guard sampleMode, !offline, case AgentFailure.unreachable = error else { return false }
        return true
    }
    private func plain(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Something went wrong. Try again in a moment."
    }

    func save() { if keepsBetweenLaunches { Snapshot.save(self) } }
}

extension SourceKind {
    /// The name this source has in `Signals`, `Step` and `Evidence`.
    var signalName: String { switch self { case .health: "sleep"; case .music: "playlists"; case .location: "places"; default: rawValue } }
}

/// Reads yes or no from a short reply. Unsure means nil, and the item stays "asked".
enum Answer {
    static func isYes(_ reply: String) -> Bool? {
        let t = " " + reply.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "can't wait", with: "yes")
            .replacingOccurrences(of: "[^a-z']+", with: " ", options: .regularExpression) + " "
        func has(_ words: [String]) -> Bool { words.contains { t.contains(" \($0) ") } }
        if has(["can't", "cannot", "can not", "not free", "busy", "rain check", "won't", "not sunday", "another time", "wish i could", "no"]) { return false }
        if has(["yes", "yeah", "yep", "yup", "yesss", "sure", "of course", "love to", "i'd love", "i'm in", "i'm free", "sounds good", "sounds great", "perfect", "absolutely", "definitely", "see you", "count me in"]) { return true }
        return nil
    }
}

/// A second net on the phone, so danger is never missed because the network was. The agent does the careful reading.
enum SafetyWords {
    private static let pattern = try! NSRegularExpression(pattern:
        #"\b(kill(ing)? myself|end(ing)? (my life|it all)|suicid(e|al)|want(ed)? to die|wanna die|better off dead|hurt(ing)? myself|cut(ting)? myself|harm(ing)? myself|self[- ]harm|(don't|dont|do not) want to (be alive|live|be here anymore|wake up)|no reason to live|overdos(e|ing))\b"#,
        options: .caseInsensitive)
    static func found(in text: String) -> Bool {
        let t = text.replacingOccurrences(of: "\u{2019}", with: "'")
        return pattern.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil
    }
}
