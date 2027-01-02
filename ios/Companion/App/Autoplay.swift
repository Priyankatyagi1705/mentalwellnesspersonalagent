import SwiftUI

/// Walks the whole story hands-free for filming: `-autoplay`, with `-pace 1.3` to slow it down.
/// It calls the same store actions a finger would, against the real agent when it can be reached.
@MainActor struct Autoplay {
    private let store: Store
    private let pace: Double
    init(_ store: Store) { self.store = store; pace = store.options.pace }

    private func hold(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds * pace)) }
    /// Waits for real work, however long it takes, but never forever.
    private func until(_ limit: Double = 120, _ done: () -> Bool) async {
        let end = Date().addingTimeInterval(limit)
        while !done(), Date() < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func run() async {
        store.name = ""; store.topic = ""
        await hold(4)
        store.name = "Riya"
        await hold(1.4)
        store.setTopic("A breakup")
        await hold(2.5)
        await store.say("We used to cook dinner together every Sunday. Now those evenings just feel really long.")
        await hold(3)
        await store.begin()
        await hold(2)

        await store.importChats(["Sam", "Maya"])
        await hold(1.1)
        for kind in [SourceKind.health, .journal, .calendar, .notes, .music, .location] {
            await store.connect(kind)
            await hold(0.55)
        }
        await hold(1.8)

        store.setHelps(SampleLife(now: store.now).helps)
        store.go(.helps)
        await hold(5)

        await store.read()
        if store.problem != nil { await hold(2); await store.read() }
        guard store.insight != nil else { return }
        await hold(9)

        Task { await store.confirmInsight() }
        await until { store.plan != nil || store.problem != nil }
        await hold(3.5)
        await speak()
        guard store.stage == .home else { return }          // safety came first
        await hold(2.5)
        guard store.plan != nil else { return }

        store.go(.plan)
        await hold(6)
        for item in store.plan?.items ?? [] {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { _ = store.picked.insert(item.id) }
            await hold(0.8)
        }
        await hold(1.5)
        if store.plan?.message != nil {
            await store.sendMessage(store.plan?.message?.text ?? "")
            await hold(4)
        }
        // Picks are settled today; the walk itself is on the day.
        await store.confirmPicks()
        show(.planSet)
        await hold(4)
        await store.acceptPlan()
        // Not scaled: the walk screen keeps its own time.
        await until(36) { store.stage != .walk }
        if store.stage == .walk { store.go(.checkin) }
        await hold(4.5)
        withAnimation(.easeInOut(duration: 0.4)) { store.feeling = "better" }
        await hold(2.4)
        await store.checkin("better")
        await until(60) { store.stage == .learned || store.problem != nil }
        await hold(7)
        await store.loadMemories()
        store.tab = .you
        store.go(.home)
        await hold(7)
        store.tab = .today
    }

    private func show(_ cue: Store.Cue) {
        withAnimation(.easeInOut(duration: 0.8)) { store.visit += 1; store.cue = cue }
    }

    /// Plays the bundled spoken line out loud with the listening state, then sends that same clip to be understood.
    private func speak() async {
        guard let clip = RecordedAgent.sampleClip else { return }
        store.heard = ""; store.said = ""
        store.talk = .listening
        await store.voice.speak("", clip: clip) { store.level = $0 }
        store.level = 0
        guard store.talk == .listening else { return }
        await store.converse(audio: clip, text: nil)
        // No ears on the server yet: say the same thing in writing.
        if store.said.isEmpty, store.stage == .home { await store.say("Honestly, I've been kind of dreading this Sunday.") }
    }
}
