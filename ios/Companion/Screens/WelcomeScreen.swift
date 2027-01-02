import SwiftUI

/// It speaks first, and one tap is enough.
@MainActor struct WelcomeScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    enum Beat: Int { case asleep, name, hard, more }
    @State private var beat: Beat = .asleep
    @State private var name = ""
    @State private var topic: String?
    @State private var typed = ""
    @FocusState private var writing: Bool
    @FocusState private var typing: Bool
    @Namespace private var space

    private let topics = ["Work", "A breakup", "Family", "Money", "I'd rather not say"]

    var body: some View {
        GeometryReader { geo in
            let tight = geo.size.height < 640 || typing || writing
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Logo(size: 64)
                        .padding(.top, tight ? 24 : geo.size.height * 0.14)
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
        // Spoken or typed, their words show up here and travel with everything else.
        .onChange(of: store.heard) { _, words in if beat == .more, !words.isEmpty { withAnimation(.settle) { store.told = words } } }
        .onChange(of: store.topic) { _, new in if !new.isEmpty, new != topic { choose(new) } }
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
            case .more:
                if let topic {
                    Chip(title: topic, selected: true) { store.told = ""; withAnimation(.settle) { beat = .hard } }
                        .matchedGeometryEffect(id: topic, in: space)
                        .accessibilityHint("Choose something else")
                        .padding(.bottom, 20)
                }
                Spoken(text: store.told.isEmpty ? "Want to tell me more?" : "Thank you for telling me.", delay: 0.2).font(.hero).id(store.told.isEmpty)
                if store.told.isEmpty {
                    Text("It helps me understand why it's hard. Say as much or as little as you like.")
                        .font(.copy).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                    TalkButton().padding(.top, 26).reveal(0.4)
                    HStack(spacing: 10) {
                        TextField("", text: $typed, prompt: Text("Or type it here").foregroundStyle(Ink.faint), axis: .vertical)
                            .textFieldStyle(.plain).font(.copy).lineLimit(1...4).focused($writing).accessibilityLabel("Type it here")
                        if !typed.trimmingCharacters(in: .whitespaces).isEmpty {
                            Button { let words = typed; writing = false; typed = ""; Task { await store.say(words) } } label: {
                                Image(systemName: "arrow.up.circle.fill").font(.system(size: 30)).foregroundStyle(Ink.peach)
                            }
                            .buttonStyle(.plain).accessibilityLabel("Send")
                        }
                    }
                    .padding(.horizontal, 18).frame(minHeight: 56).background(Ink.card, in: .rect(cornerRadius: 16)).padding(.top, 12).reveal(0.5)
                } else {
                    Text("\u{201C}\(store.told)\u{201D}").font(.journal).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Ink.card, in: .rect(cornerRadius: 16)).padding(.top, 18)
                    SaidNote().padding(.top, 14)
                }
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
            .background(Ink.card, in: .rect(cornerRadius: 16))
            .accessibilityLabel("Your first name")
    }

    @ViewBuilder private var footer: some View {
        switch beat {
        case .asleep, .hard: EmptyView()
        case .name:
            if !clean.isEmpty { PrimaryButton(title: "That's me", action: giveName).transition(.opacity.combined(with: .move(edge: .bottom))) }
        case .more:
            VStack(spacing: 12) {
                ProblemNote(retryTitle: "Okay") {}
                if !store.told.isEmpty { PrimaryButton(title: "Continue", busy: store.working) { Task { await start() } } }
                else if store.talk == .idle || store.talk == .denied { QuietButton(title: "Skip for now") { Task { await start() } } }
            }
        }
    }

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func wake() async {
        guard beat == .asleep else { return }
        if !store.topic.isEmpty { topic = store.topic; beat = .more; return }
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
        store.setTopic(t); topic = t
        Haptic.soft()
        withAnimation(.settle) { beat = .more }
    }
    private func start() async {
        await store.begin()
        if store.stage == .welcome, store.problem == nil { store.go(.connect) }
    }
}
