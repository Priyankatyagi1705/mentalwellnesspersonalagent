import SwiftUI

/// It speaks first, and one tap is enough.
@MainActor struct WelcomeScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var typeSize
    enum Beat: Int { case asleep, name, hard, enough }
    @State private var beat: Beat = .asleep
    @State private var name = ""
    @State private var topic: String?
    @State private var ready = false
    @FocusState private var typing: Bool
    @Namespace private var space

    private let topics = ["Work", "A breakup", "Family", "Money", "I'd rather not say"]

    var body: some View {
        GeometryReader { geo in
            let tight = geo.size.height < 640 || typing
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    creature(size: typeSize.isAccessibilitySize ? 130 : tight ? 160 : beat.rawValue <= 1 ? 264 : 224)
                        .frame(maxWidth: .infinity)
                        .padding(.top, tight ? 8 : geo.size.height * 0.06)
                    words.padding(.top, tight ? 18 : 30)
                    Spacer(minLength: 24)
                    footer
                }
                .padding(.horizontal, Gap.side).padding(.bottom, 12)
                .frame(maxWidth: 560, minHeight: geo.size.height, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(Ink.cream)
        .background { DayBackground().ignoresSafeArea() }
        .task { await wake() }
        // The name or topic can also arrive from outside, as in the hands-free demo.
        .onChange(of: store.name) { _, new in
            guard beat == .name, !new.isEmpty else { return }
            withAnimation(.settle) { name = new }
            Task { try? await Task.sleep(for: .seconds(0.7)); giveName() }
        }
        .onChange(of: store.topic) { _, new in if !new.isEmpty, new != topic { choose(new) } }
    }

    private func creature(size: CGFloat) -> some View {
        Creature(mood: mood)
            .frame(width: size, height: size)
            .scaleEffect(beat == .asleep && !still ? 0.92 : 1, anchor: .bottom)
            .accessibilityLabel("Companion, a small round creature")
    }
    private var mood: Mood {
        switch beat {
        case .asleep: .asleep
        case .name: typing ? .listening : .happy
        case .hard: .listening
        case .enough: .happy
        }
    }

    @ViewBuilder private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch beat {
            case .asleep: Color.clear.frame(height: 1)
            case .name:
                Spoken(text: "Hi, I'm Companion. What should I call you?").font(.hero)
                nameField.reveal(1).padding(.top, 22)
            case .hard:
                Spoken(text: "Hi \(store.name). What's been hard lately?").font(.hero)
                Flow(spacing: 10) {
                    ForEach(Array(topics.enumerated()), id: \.element) { i, t in
                        Chip(title: t) { choose(t) }
                            .matchedGeometryEffect(id: t, in: space)
                            .reveal(0.7 + Double(i) * 0.08)
                    }
                }
                .padding(.top, 24)
            case .enough:
                if let topic {
                    Chip(title: topic, selected: true) { withAnimation(.settle) { beat = .hard } }
                        .matchedGeometryEffect(id: topic, in: space)
                        .accessibilityHint("Choose something else")
                        .padding(.bottom, 20)
                }
                Spoken(text: "That's enough for now. You don't have to explain it.", delay: 0.35).font(.hero)
            }
        }
        .transition(.opacity)
    }

    private var nameField: some View {
        TextField("", text: $name, prompt: Text("Your first name").foregroundStyle(Ink.faint))
            .textFieldStyle(.plain).font(.title).focused($typing).submitLabel(.continue)
            #if os(iOS)
            .textContentType(.givenName).textInputAutocapitalization(.words).autocorrectionDisabled()
            #endif
            .onSubmit(giveName)
            .padding(.horizontal, 20).frame(minHeight: 64)
            .background(Ink.card, in: .rect(cornerRadius: 22))
            .accessibilityLabel("Your first name")
    }

    @ViewBuilder private var footer: some View {
        switch beat {
        case .asleep, .hard: EmptyView()
        case .name:
            if !clean.isEmpty { PrimaryButton(title: "That's me", action: giveName).transition(.opacity.combined(with: .move(edge: .bottom))) }
        case .enough:
            VStack(spacing: 12) {
                ProblemNote { await start() }
                if ready {
                    PrimaryButton(title: "Let's go", busy: store.working) { Task { await start() } }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
    }

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func wake() async {
        guard beat == .asleep else { return }
        if !store.topic.isEmpty { topic = store.topic; beat = .enough; ready = true; return }
        if !store.name.isEmpty { beat = .hard; return }
        try? await Task.sleep(for: .seconds(still ? 0.1 : 0.9))
        withAnimation(.spring(response: 0.7, dampingFraction: 0.65)) { beat = .name }
        Haptic.soft()
    }
    private func giveName() {
        guard !clean.isEmpty, beat == .name else { return }
        typing = false
        store.name = clean
        Haptic.tap()
        withAnimation(.settle) { beat = .hard }
    }
    private func choose(_ t: String) {
        store.topic = t; topic = t; ready = false
        Haptic.soft()
        withAnimation(.settle) { beat = .enough }
        Task {
            try? await Task.sleep(for: .seconds(still ? 0.2 : 1.4))
            withAnimation(.settle) { ready = true }
        }
    }
    private func start() async {
        await store.begin()
        if store.stage == .welcome, store.problem == nil { store.go(.connect) }
    }
}
