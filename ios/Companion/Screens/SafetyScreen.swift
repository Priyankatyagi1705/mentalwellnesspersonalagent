import SwiftUI

/// Calm and immediate. The creature stays out of it.
@MainActor struct SafetyScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        Page {
            TopBar(backTitle: "Go back") { store.go(store.insight == nil && store.signals == Signals() ? .welcome : .home) }
            Headline(text: "Talk to someone now", support: "988 is free, private and open all night.").padding(.top, 12)
            VStack(spacing: 12) {
                Button { open("tel:988") } label: { row("Call 988", "phone.fill", main: true) }
                Button { open("sms:988") } label: { row("Text 988", "message.fill") }
                if let friend = store.signals.trusted {
                    CallTrusted(name: friend.name) { row("Call \(friend.name)", "person.fill") }
                }
            }
            .buttonStyle(.plain).padding(.top, 28)
            Text("If you're in danger right now, call 911.").font(.lead).fixedSize(horizontal: false, vertical: true).padding(.top, 26)
        } footer: { EmptyView() }
    }
    private func row(_ title: String, _ icon: String, main: Bool = false) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 22, weight: .semibold)).frame(width: 30)
            Text(title).font(main ? .hero : .title)
            Spacer(minLength: 0)
        }
        .foregroundStyle(main ? Ink.night : Ink.cream)
        .padding(.horizontal, 24).frame(maxWidth: .infinity, minHeight: main ? 104 : 80)
        .background(main ? Ink.cream : Ink.card, in: .rect(cornerRadius: 28)).contentShape(Rectangle())
    }
    private func open(_ s: String) { Haptic.tap(); if let u = URL(string: s) { openURL(u) } }
}
