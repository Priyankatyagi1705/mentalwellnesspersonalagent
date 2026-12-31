import SwiftUI

/// Days ahead, already on it. The sky at the bottom is the time it really is.
@MainActor struct HomeScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var talking = false

    var body: some View {
        ZStack {
            if talking {
                NightTalk(length: 10) { withAnimation(.easeInOut(duration: 0.6)) { talking = false; store.lateHour = false } }
                    .transition(.opacity)
            } else { home.transition(.opacity) }
        }
        .onChange(of: store.talk) { _, t in if t == .listening, !talking { talk() } }
    }

    private var home: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                DayBackground(time: sky, horizon: 0.72).ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        TopBar(back: nil) {
                            Button { store.go(.memory) } label: {
                                Label("What I know", systemImage: "heart.text.square.fill").font(.copy.weight(.semibold)).target()
                            }
                            Spacer()
                            Button { store.go(.safety) } label: {
                                Label("Help now", systemImage: "phone.fill").font(.copy.weight(.semibold)).target()
                            }
                        }
                        .buttonStyle(.plain)
                        Headline(text: greeting.0, support: greeting.1).padding(.top, 6)
                        next.padding(.top, 20)
                        ProblemNote { await store.preparePlan() }.padding(.top, 12)
                        Spacer(minLength: 12)
                        VStack(spacing: 10) {
                            if let line { Said(text: line).reveal(0.7) }
                            Creature(mood: store.wantsSpace ? .calm : .happy)
                                .frame(width: geo.size.height < 660 ? 104 : 196, height: geo.size.height < 660 ? 104 : 196)
                                .accessibilityHidden(true)
                            Button { talk() } label: {
                                Label(late ? "Rough night? Just talk" : "Rough day? Just talk", systemImage: "mic.fill").font(.lead)
                                    .foregroundStyle(Ink.cream)
                                    .padding(.horizontal, 24).frame(minHeight: 56)
                                    .background(Ink.card, in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, Gap.side).padding(.bottom, 14)
                    .frame(maxWidth: 560, minHeight: geo.size.height, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            }
        }
        .foregroundStyle(Ink.cream)
    }

    /// One small true thing, said by the creature.
    private var line: String? {
        if store.wantsSpace { return nil }
        if store.feeling != nil { return store.learned.first?.title }
        if let sky = store.plan?.sky { return "\(sky.words). Sunset's at \(When.time(sky.sunset))." }
        if store.working { return "Seeing what could make it nicer." }
        return nil
    }
    private var planDay: String? { store.plan.flatMap { When.weekday(day: $0.day) } ?? store.hardDay }

    private var greeting: (String, String?) {
        if store.wantsSpace { return ("Quiet tonight.", "I'm here if you change your mind.") }
        guard let day = planDay else { return ("Hi\(store.name.isEmpty ? "" : " \(store.name)").", "Share a little, and I'll look ahead for you.") }
        if store.feeling != nil { return ("Next \(day) is on me.", "Ideas ready by \(store.readyDay).") }
        let today = When.weekday(of: store.now)
        if today == day { return ("It's \(day). I've got you.", nil) }
        return ("It's only \(today). I'm already on \(day).", nil)
    }

    /// What is coming, and the one thing to do about it.
    @ViewBuilder private var next: some View {
        if store.feeling != nil { watching(button: false) }
        else if let plan = store.plan, !store.wantsSpace {
            Button { Haptic.tap(); store.go(.plan) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if store.planPreparedBy == "automation" {
                        Label("Prepared while you were away", systemImage: "moon.stars.fill").font(.small.weight(.semibold)).padding(.bottom, 6)
                    }
                    Text(store.picked.isEmpty ? "\(Count.word(plan.items.count)) \(plan.items.count == 1 ? "idea" : "ideas") for \(planDay ?? "tonight")" : "You're set for \(planDay ?? "tonight")").font(.title)
                    HStack(alignment: .firstTextBaseline) {
                        if let first = plan.items.map(\.at).min() { Text("From \(When.time(first))").font(.copy) }
                        Spacer()
                        Image(systemName: "arrow.right").font(.system(size: 20, weight: .bold))
                    }
                }
                .multilineTextAlignment(.leading)
                .foregroundStyle(Ink.onPeach)
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .background(Ink.peach, in: .rect(cornerRadius: 28))
                .contentShape(.rect(cornerRadius: 28))
            }
            .buttonStyle(SquishStyle()).reveal(0.2)
            .accessibilityHint("Opens the ideas")
        } else if store.insight != nil { watching(button: !store.wantsSpace)
        } else {
            PrimaryButton(title: "Choose what I can read") { store.go(.connect) }.reveal(0.2)
        }
    }
    private func watching(button: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let window {
                VStack(alignment: .leading, spacing: 2) {
                    Text("I'm watching for").font(.small).foregroundStyle(Ink.soft)
                    Text(window).font(.title)
                }
            }
            if button, store.working, let step = store.steps.last {
                // The plan is being made right now: show the real step.
                Button { store.go(.plan) } label: {
                    HStack(spacing: 12) {
                        ProgressView().controlSize(.small)
                        Text(step.title).font(.lead).contentTransition(.opacity)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 15, weight: .bold))
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Shows what I'm working on")
            } else if button {
                PrimaryButton(title: "See some ideas", busy: store.working) {
                    store.go(.plan)
                    Task { await store.preparePlan() }
                }
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.card, in: .rect(cornerRadius: 28)).reveal(0.2)
    }
    private var window: String? { store.insight.map { "\(When.weekday($0.weekday)), \(When.window($0.startHour, $0.endHour))" } }
    private var sky: Double {
        let c = Week.calendar.dateComponents([.hour, .minute], from: store.now), h = Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
        return min(1, max(0, (h - 6) / 12))
    }
    /// Night only when it is night. At noon the sky stays bright.
    private var late: Bool { let h = Week.calendar.component(.hour, from: store.now); return h >= 18 || h < 5 }
    private func talk() {
        Haptic.soft()
        withAnimation(.easeInOut(duration: 0.8)) { talking = true; store.lateHour = late }
    }
}

/// What the creature is saying, above its head.
@MainActor struct Said: View {
    var text: String
    var body: some View {
        Text(text).font(.copy.weight(.medium)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background {
                VStack(spacing: -9) {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                    RoundedRectangle(cornerRadius: 4).frame(width: 16, height: 16).rotationEffect(.degrees(45))
                }
                .foregroundStyle(Ink.card).padding(.bottom, -8)
            }
            .frame(maxWidth: 290).padding(.bottom, 8)
            .accessibilityLabel("Companion says: \(text)")
    }
}

/// Ten seconds, no typing, no advice back. Then "Got it." and the time.
@MainActor struct NightTalk: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    var close: () -> Void
    enum Beat { case listening, got, typing }
    @State private var beat: Beat = .listening
    @State private var start = Date()
    @State private var ended = Date()
    @State private var text = ""
    @FocusState private var focused: Bool
    let length: Double
    init(length: Double = 10, close: @escaping () -> Void) { self.length = length; self.close = close }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: leave) { Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).target() }
                    .buttonStyle(.plain).accessibilityLabel("Close")
                Spacer()
            }
            .padding(.horizontal, 10)
            Spacer(minLength: 8)
            Text(beat == .got ? "Got it. \(When.time(ended))" : beat == .typing ? "Type it instead" : "I'm listening").font(.hero).contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            Text(line).font(beat == .got && !store.heard.isEmpty ? .journal : .lead).foregroundStyle(beat == .got ? Ink.cream : Ink.soft).multilineTextAlignment(.center)
                .frame(maxWidth: 320, minHeight: 84, alignment: .top).padding(.top, 10)
                .contentTransition(.opacity).animation(.easeOut, value: line)
            ring.padding(.vertical, 12)
            if beat == .got, !store.said.isEmpty {
                Text(store.said).font(.lead).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Gap.side).padding(.top, 8).transition(.opacity)
            }
            Spacer(minLength: 8)
            controls.padding(.horizontal, Gap.side).padding(.bottom, 12)
        }
        .foregroundStyle(Ink.cream)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { DayBackground().ignoresSafeArea() }
        .task { await listen() }
        .onChange(of: store.talk) { old, t in
            if t == .denied { withAnimation(.settle) { beat = .typing } }
            else if old == .listening, beat == .listening { withAnimation(.settle) { beat = .got }; Haptic.success() }
        }
        .animation(.settle, value: store.said)
    }

    private var line: String {
        switch beat {
        case .typing: "I can't use the microphone right now."
        case .got: store.heard
        case .listening: store.heard.isEmpty ? "Ten seconds. No advice back." : store.heard
        }
    }
    private var ring: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: beat != .listening)) { t in
            let k = beat == .listening ? min(1, max(0, t.date.timeIntervalSince(start) / length)) : beat == .got ? 1 : 0
            Creature(mood: beat == .got ? .calm : .listening, level: store.level)
                .frame(width: 190, height: 190)
                .frame(width: 262, height: 262)
                .background {
                    Circle().fill(Ink.card)
                    Circle().fill(Ink.peach.opacity(0.22)).scaleEffect(still ? 1 : 1 + store.level * 0.16)
                }
                .overlay { Circle().trim(from: 0, to: k).stroke(Ink.peach, style: .init(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90)) }
        }
        .accessibilityHidden(true)
    }
    @ViewBuilder private var controls: some View {
        switch beat {
        case .listening: PrimaryButton(title: "That's all") { Task { await finish() } }
        case .got: PrimaryButton(title: store.lateHour ? "Good night" : "Done", action: close)
        case .typing:
            VStack(spacing: 14) {
                TextField("", text: $text, prompt: Text("Today was...").foregroundStyle(Ink.faint), axis: .vertical)
                    .textFieldStyle(.plain).font(.lead).lineLimit(1...4).focused($focused)
                    .padding(18).background(Ink.raised, in: .rect(cornerRadius: 20)).accessibilityLabel("What's on your mind")
                MainAction(title: "That's all", missing: text.isEmpty ? "Take your time" : nil) {
                    let words = text; focused = false
                    withAnimation(.settle) { beat = .got }
                    Haptic.success()
                    Task { await store.say(words) }
                }
            }
        }
    }
    private func listen() async {
        if store.talk != .listening { await store.startTalking() }
        guard store.talk != .denied else { beat = .typing; return }
        start = Date()
        try? await Task.sleep(for: .seconds(length))
        if !Task.isCancelled { await finish() }
    }
    private func finish() async {
        guard beat == .listening else { return }
        ended = Date()
        withAnimation(.settle) { beat = .got }
        Haptic.success()
        await store.stopTalking()
    }
    private func leave() {
        if beat == .listening { Task { await store.stopTalking() } }
        close()
    }
}
