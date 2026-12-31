import SwiftUI

/// Its promises, shown rather than listed: the lock screen anyone could see, and the one message a day.
@MainActor struct RulesScreen: View {
    @Environment(Store.self) private var store
    @State private var shown = false

    var body: some View {
        Page {
            SetupBar(step: 3) { store.go(.helps) }
            Headline(text: "You're in charge")
            lockScreen.padding(.top, 20)
            VStack(alignment: .leading, spacing: 18) {
                rule("hand.raised.fill", Ink.sun, "I ask before I do anything", 0.9)
                rule("bell.fill", Ink.sky, "One message a day, never late", 1.05)
                rule("phone.fill", Ink.peach, danger, 1.2)
                rule("heart.fill", Ink.lilac, "I'm a companion, not a therapist", 1.35)
            }
            .padding(.top, 26)
        } footer: {
            PrimaryButton(title: "Sounds good") {
                Haptic.soft()
                Task {
                    // Asked here, under the picture of exactly what it would look like.
                    await store.notifier.ask()
                    guard store.stage == .rules else { return }
                    store.go(.reading)
                    await store.read()
                }
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(0.55))
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { shown = true }
            Haptic.soft()
        }
    }

    private var danger: String {
        store.signals.trusted.map { "In danger, I show 988 and \($0.name)" } ?? "In danger, I show 988 right away"
    }

    /// Exactly what someone glancing at the phone would see.
    private var lockScreen: some View {
        ZStack(alignment: .bottom) {
            SkyScene(progress: 0.5, pink: 0.9).accessibilityHidden(true)
            VStack(spacing: 14) {
                Text(When.time(store.now).components(separatedBy: " ")[0]).font(.system(size: 60, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.2), radius: 8)
                HStack(spacing: 12) {
                    Creature(mood: .happy).frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Companion").font(.small.weight(.semibold))
                        Text("Something is ready when you are.").font(.small)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color(hex: 0x33271F))
                .padding(12)
                .background(.white.opacity(0.94), in: .rect(cornerRadius: 22))
                .offset(y: shown ? 0 : -24).opacity(shown ? 1 : 0)
            }
            .padding(14)
        }
        .frame(height: 230)
        .clipShape(.rect(cornerRadius: 30))
        .overlay(alignment: .topLeading) {
            Text("Your lock screen").font(.small.weight(.semibold)).foregroundStyle(.white).padding(16)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your lock screen only ever says: Something is ready when you are. No names, no feelings.")
    }
    private func rule(_ icon: String, _ tint: Color, _ text: String, _ delay: Double) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .frame(width: 42, height: 42).background(tint, in: .circle).accessibilityHidden(true)
            Text(text).font(.lead).fixedSize(horizontal: false, vertical: true)
        }
        .reveal(delay)
    }
}
