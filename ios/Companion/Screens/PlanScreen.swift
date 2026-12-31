import SwiftUI

/// Options, never orders. Other people get asked, never assumed.
@MainActor struct PlanScreen: View {
    @Environment(Store.self) private var store
    @State private var asking = false
    @State private var own = false
    @State private var celebrations = 0
    enum Ending { case none, set, space }
    @State private var ending: Ending
    init(ending: Ending = .none) { _ending = State(initialValue: ending) }

    var body: some View {
        Group {
            switch ending {
            case .set: allSet.transition(.opacity)
            case .space: space.transition(.opacity)
            case .none:
                if let plan = store.plan, !(store.working && plan.items.isEmpty) { options(plan).transition(.opacity) }
                else { making.transition(.opacity) }
            }
        }
        .sheet(isPresented: $asking) { if let m = store.plan?.message { AskSheet(message: m) } }
        .sheet(isPresented: $own) {
            WordsSheet(title: "What do you feel like?", hint: "Tell me", examples: ["Stay in and cook", "Make dinner earlier", "Something shorter"],
                       send: "Make it that") { words in Task { await store.say(words) } }
        }
        .onChange(of: status) { _, now in
            if now == "confirmed" { Haptic.success(); celebrations += 1 }
            if now == "declined", let id = friendItem?.id { withAnimation(.settle) { _ = store.picked.remove(id) } }
        }
    }

    private var day: String { store.plan.flatMap { store.isToday($0.day) ? "tonight" : When.weekday(day: $0.day) } ?? store.hardDay ?? "tonight" }
    private var onDay: String { day == "tonight" ? "tonight" : "on \(day)" }

    // MARK: Making it

    private var making: some View {
        Page {
            TopBar { store.go(.home) }
            HeadRow(text: "Working on \(day)", mood: store.problem == nil ? .curious : .concerned)
            VStack(spacing: 10) {
                ForEach(store.steps) { s in
                    HStack(spacing: 14) {
                        Image(systemName: SourceIcon.name(s.source)).font(.system(size: 17, weight: .semibold))
                            .frame(width: 42, height: 42).background(tint(source: s.source), in: .rect(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.title).font(.lead)
                            if !s.detail.isEmpty { Text(s.detail).font(.small).foregroundStyle(Ink.soft) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if store.working, s.id == store.steps.last?.id { ProgressView().controlSize(.small) }
                        else { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.peachText) }
                    }
                    .padding(14).background(Ink.card, in: .rect(cornerRadius: 22))
                    .accessibilityElement(children: .combine)
                    .reveal()
                }
            }
            .padding(.top, 20).animation(.settle, value: store.steps.count)
        } footer: {
            ProblemNote { await store.preparePlan() }
            if !store.working, store.problem == nil {
                PrimaryButton(title: "Find some ideas") { Task { await store.preparePlan() } }
            }
        }
    }
    private func tint(source: String) -> Color {
        switch source { case "sky", "location": Ink.sun; case "calendar", "sleep": Ink.leaf; case "music", "messages": Ink.sky; default: Ink.lilac }
    }

    // MARK: Options

    private func options(_ plan: Plan) -> some View {
        Page {
            TopBar { store.go(.home) }
            Headline(text: "What sounds good \(onDay)?")
            SaidNote().padding(.top, store.said.isEmpty && store.talk != .thinking ? 0 : 14)
            SkyStrip(sky: plan.sky)
                .overlay(alignment: .bottomTrailing) {
                    // Sitting in the view it is offering.
                    Creature(mood: !store.picked.isEmpty ? .happy : .curious, cheer: celebrations).frame(width: 92, height: 92)
                        .padding(.trailing, 22).padding(.bottom, 10).accessibilityHidden(true)
                }
                .padding(.top, 14).reveal(0.05)
            VStack(spacing: 10) {
                ForEach(Array(plan.items.enumerated()), id: \.element.id) { i, item in
                    option(item, plan).reveal(0.12 + Double(i) * 0.07)
                }
                if !store.picked.isEmpty { others }
            }
            .padding(.top, 14)
            OfflineNote().padding(.top, 14)
        } footer: {
            ProblemNote { await go() }
            Group {
                if store.picked.isEmpty { others } else { PrimaryButton(title: choice(plan), busy: store.working) { Task { await go() } } }
            }
            .animation(.settle, value: store.picked)
        }
        .overlay { Celebration(trigger: celebrations).ignoresSafeArea() }
    }

    @ViewBuilder private func option(_ item: PlanItem, _ plan: Plan) -> some View {
        let friend = item.id == friendItem?.id, on = store.picked.contains(item.id)
        VStack(alignment: .leading, spacing: 8) {
            OptionCard(title: item.title,
                       detail: friend ? friendDetail(item) : "\(When.time(item.at)). \(brief(item.detail))",
                       icon: HelpsScreen.icon(item.kind), tint: HelpsScreen.tint(item.kind), selected: on) { tap(item, friend) }
            if friend, let reply = store.reply, status == "confirmed" || status == "declined" {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .bottom, spacing: 10) {
                        Bubble(text: reply)
                        if simulated { Text("Demo reply").font(.small).foregroundStyle(Ink.soft).fixedSize() }
                    }
                    if status == "declined" { Text("That's okay. The other ideas are still good.").font(.copy).padding(.top, 4).padding(.leading, 14) }
                }
                .padding(.leading, 12).transition(.opacity.combined(with: .offset(y: 12)))
            } else if friend, status == "asked", !simulated, let who = plan.message?.to {
                // A real message went out from the person's own phone, so only they can see the answer.
                Flow(spacing: 8) {
                    Chip(title: "\(who) said yes") { withAnimation(.settle) { store.recordAnswer(yes: true) } }
                    Chip(title: "Not this time") { withAnimation(.settle) { store.recordAnswer(yes: false) } }
                }
                .padding(.leading, 12)
            }
        }
        .animation(.settle, value: status)
    }

    /// The item that needs someone else's yes.
    private var friendItem: PlanItem? { store.plan?.items.first { $0.status != nil && $0.status != "ready" } }
    private var status: String {
        let s = friendItem?.status ?? "ready"
        if s == "askFirst", store.messageStatus == .sending { return "asked" }
        return s
    }
    private func friendDetail(_ item: PlanItem) -> String {
        let who = store.plan?.message?.to ?? "them", t = When.time(item.at)
        return switch status {
        case "asked": "\(t). Waiting for \(who)"
        case "confirmed": "\(t). \(who) said yes"
        case "declined": "\(who) can't make it"
        default: "\(t). Not asked yet"
        }
    }
    private func tap(_ item: PlanItem, _ friend: Bool) {
        if friend, status == "askFirst" { asking = true; return }
        if friend, status == "declined" { return }
        Haptic.tap()
        withAnimation(.settle) { if store.picked.remove(item.id) == nil { store.picked.insert(item.id) } }
    }
    /// The first thought of a longer line. The card is a choice, not a briefing.
    private func brief(_ s: String) -> String { s.components(separatedBy: ". ").first?.components(separatedBy: ",").first ?? s }
    /// Saying no, or saying something else, is always one tap away.
    private var others: some View {
        Pair {
            QuietButton(title: "Just give me space", action: giveSpace)
        } second: {
            QuietButton(title: "Make my own plan") { own = true }
        }
    }
    private var simulated: Bool { store.sampleMode }
    private func choice(_ plan: Plan) -> String {
        let n = store.picked.intersection(plan.items.map(\.id)).count
        switch n {
        case 1: return "This one"
        case plan.items.count: return "All of it"
        default: return "These \(Count.word(n).lowercased())"
        }
    }
    private func go() async {
        Haptic.success()
        if let plan = store.plan, !store.isToday(plan.day) {
            withAnimation(.settle) { ending = .set }
            await store.confirmPicks()
        } else { await start() }
    }
    private func start() async {
        await store.acceptPlan()
        if store.stage == .plan, store.problem == nil { store.go(.walk) }
    }

    // MARK: Endings

    private var allSet: some View {
        Page(land: true) {
            Creature(mood: .happy).frame(width: 224, height: 224).frame(maxWidth: .infinity).padding(.top, 28).accessibilityHidden(true)
            Headline(text: "See you \(day).", support: first).padding(.top, 24)
        } footer: {
            ProblemNote { await start() }
            PrimaryButton(title: "Done") { store.go(.home) }
            QuietButton(title: "Demo: skip to \(day)") { Task { await start() } }
        }
    }
    /// The next real thing on their own list.
    private var first: String? {
        store.plan?.items.filter { store.picked.contains($0.id) }.min { $0.at < $1.at }.map { "First up at \(When.time($0.at)): \($0.title)." }
    }
    private func giveSpace() {
        Haptic.soft()
        withAnimation(.easeInOut(duration: 0.6)) { ending = .space }
        Task { await store.giveMeSpace() }
    }
    private var space: some View {
        Page(land: true) {
            Creature(mood: .calm).frame(width: 224, height: 224).frame(maxWidth: .infinity).padding(.top, 28).accessibilityHidden(true)
            Headline(text: "Okay. The night is yours.", support: "That's a real answer. I'll stay quiet.").padding(.top, 24)
        } footer: {
            PrimaryButton(title: "Thanks") { store.go(.home) }
        }
    }
}

extension Sky {
    /// A forecast is a guess, so it reads like one.
    var words: String { pinkChance >= 0.6 ? "Good chance of a pink sky" : pinkChance >= 0.35 ? "Might turn pink" : "Probably a quiet sky" }
}

/// The real forecast, as a sky.
@MainActor struct SkyStrip: View {
    var sky: Sky?
    var body: some View {
        SkyScene(progress: 0.5, pink: sky?.pinkChance ?? 0.5, horizon: 0.8)
            .frame(height: 136)
            .overlay(alignment: .topLeading) {
                if let sky {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(sky.words).font(.lead)
                        Text("Sunset at \(When.time(sky.sunset))").font(.copy)
                    }
                    .foregroundStyle(.white).shadow(color: Color(hex: 0x3A2140).opacity(0.7), radius: 5).padding(16)
                }
            }
            .clipShape(.rect(cornerRadius: 26))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sky.map { "\($0.words). Sunset at \(When.time($0.sunset))." } ?? "The evening sky")
    }
}

/// Read it, change it, and only then send it.
@MainActor struct AskSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var message: DraftMessage
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        SheetBody {
            Text("Ask \(message.to)?").font(.title).accessibilityAddTraits(.isHeader)
            Text("Change anything you like.").font(.copy).foregroundStyle(Ink.soft).padding(.top, 6)
            TextField("", text: $text, axis: .vertical)
                .textFieldStyle(.plain).font(.lead).lineSpacing(3).focused($editing)
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(Ink.raised, in: .rect(cornerRadius: 24))
                .padding(.top, 18).accessibilityLabel("Message to \(message.to)")
            PrimaryButton(title: "Send to \(message.to)") { send() }.disabled(text.isEmpty).padding(.top, 22)
            TextAction(title: "Skip this one") { store.skipMessage(); dismiss() }.padding(.top, 4)
            Text(store.sampleMode ? "\(message.to) is a demo contact. No real text goes out." : "Messages opens next, and you press send.")
                .font(.small).foregroundStyle(Ink.soft).frame(maxWidth: .infinity).padding(.top, 2)
        }
        .onAppear { if text.isEmpty { text = message.text } }
    }
    private func send() {
        editing = false
        let words = text, store = store
        if let id = store.plan?.items.first(where: { $0.status != nil && $0.status != "ready" })?.id { store.picked.insert(id) }
        Haptic.success()
        dismiss()
        Task {
            // Let this sheet leave before Messages takes its place.
            if !store.sampleMode { try? await Task.sleep(for: .seconds(0.6)) }
            await store.sendMessage(words)
        }
    }
}
