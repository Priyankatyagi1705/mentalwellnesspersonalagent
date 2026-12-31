import SwiftUI

/// One tap. If it was harder, real people come first.
@MainActor struct CheckinScreen: View {
    @Environment(Store.self) private var store
    @State private var answer: String?
    @State private var saving = false

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 12)
                    Creature(mood: mood).frame(width: geo.size.height < 640 ? 130 : 190, height: geo.size.height < 640 ? 130 : 190).accessibilityHidden(true)
                    VStack(spacing: 8) {
                        Text(title).font(.hero).contentTransition(.opacity).accessibilityAddTraits(.isHeader)
                        if let support { Text(support).font(.lead).foregroundStyle(Ink.soft) }
                    }
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 20)
                    Spacer(minLength: 24)
                    controls
                }
                .padding(.horizontal, Gap.side).padding(.bottom, 12)
                .frame(maxWidth: 560, minHeight: geo.size.height).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        }
        .onChange(of: store.feeling) { _, f in if answer == nil, let f { withAnimation(.settle) { answer = f } } }
        .overlay { Celebration(trigger: answer == "better" ? 1 : 0).ignoresSafeArea() }
        .foregroundStyle(Ink.cream)
        .background { DayBackground().ignoresSafeArea() }
    }

    private var day: String { store.hardDay ?? "time" }
    private var friend: Person? { store.signals.trusted }
    private var mood: Mood { switch answer { case nil: .calm; case "better": .happy; case "same": .calm; default: .concerned } }
    private var title: String {
        switch answer { case nil: "How was tonight?"; case "better": "I'm so glad."; case "same": "Okay. Still counts."; default: "I'm sorry. That's hard." }
    }
    private var support: String? {
        switch answer {
        case nil: nil
        case "better": "I'll remember what helped."
        case "same": "I'll try something different next \(day)."
        default: "You don't have to be alone with it."
        }
    }

    @ViewBuilder private var controls: some View {
        VStack(spacing: 10) {
            ProblemNote { await send(answer ?? "same") }
            switch answer {
            case nil:
                QuietButton(title: "Better than last \(day)") { choose("better") }.reveal(0.2)
                QuietButton(title: "About the same") { choose("same") }.reveal(0.28)
                QuietButton(title: "Harder") { choose("harder") }.reveal(0.36)
            case "harder":
                if let friend {
                    CallTrusted(name: friend.name) {
                        Label("Call \(friend.name)", systemImage: "phone.fill").font(.lead).foregroundStyle(Ink.onPeach)
                            .frame(maxWidth: .infinity, minHeight: 64).background(Ink.peach, in: .rect(cornerRadius: 24)).contentShape(Rectangle())
                    }.reveal(0.2)
                }
                QuietButton(title: "Get support now") { store.go(.safety) }.reveal(0.28)
                TextAction(title: "Not right now") { next() }.reveal(0.36)
            default:
                if saving { ProgressView().controlSize(.small).frame(minHeight: 56) }
            }
        }
    }
    private func choose(_ a: String) {
        if a == "harder" { Haptic.soft() } else { Haptic.success() }
        withAnimation(.settle) { answer = a }
        Task {
            // Let the answer land before the page turns.
            if a != "harder" { try? await Task.sleep(for: .seconds(2.4)) }
            await send(a)
        }
    }
    private func send(_ a: String) async { saving = true; await store.checkin(a); saving = false }
    private func next() { store.go(.learned) }
}
