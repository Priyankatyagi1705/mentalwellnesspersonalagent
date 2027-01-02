import SwiftUI

extension Ease {
    var icon: String { switch self { case .recall: "sun.max"; case .breathe: "wind"; case .outside: "figure.walk"; case .reach: "message"; case .write: "pencil.line" } }
    @MainActor func title(_ store: Store) -> String {
        switch self {
        case .recall: "Remember a better day"
        case .breathe: "Breathe with me"
        case .outside: "Step outside"
        case .reach: "Say hi to \(store.someone?.name ?? "a friend")"
        case .write: "Put it down for tonight"
        }
    }
    var detail: String {
        switch self {
        case .recall: "In your own words"
        case .breathe: "One minute"
        case .outside: "Ten minutes, no destination"
        case .reach: "You read it first, then you send it"
        case .write: "Write what keeps looping"
        }
    }
}

/// A few small things for right now, under what was just said. Never required: being heard is enough.
@MainActor struct EaseList: View {
    @Environment(Store.self) private var store
    var pick: (Ease) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("If you want, something small").font(.small.weight(.semibold)).foregroundStyle(Ink.soft)
            Panel(padding: 0) {
                let list = store.rightNow
                ForEach(list) { e in
                    Button { Haptic.tap(); pick(e) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: e.icon).font(.system(size: 17)).foregroundStyle(Ink.peachText).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.title(store)).font(.copy.weight(.semibold))
                                Text(store.helpedBefore(e) ? "Helped last time" : e.detail).font(.small).foregroundStyle(Ink.soft)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Ink.faint)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 62).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityElement(children: .combine)
                    if e != list.last { Rectangle().fill(Ink.line.opacity(0.6)).frame(height: 1).padding(.leading, 58) }
                }
            }
        }
    }
}

/// One small thing, done together. Ends by asking if it helped, so the next hard moment starts from what works.
@MainActor struct EaseScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    var ease: Ease
    var close: () -> Void
    @State private var start = Date()
    @State private var asking = false
    @State private var answered: Bool?
    @State private var words = ""
    @State private var page = 0
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).target() }
                    .buttonStyle(.plain).accessibilityLabel("Close")
                Spacer()
            }
            .padding(.horizontal, 10)
            Spacer(minLength: 8)
            if let answered {
                Image(systemName: "checkmark").font(.system(size: 40, weight: .medium)).foregroundStyle(Ink.peachText)
                Text(answered ? "I'll remember that" : "Good to know").font(.hero).padding(.top, 20).accessibilityAddTraits(.isHeader)
                Text(answered ? "Next time it gets like this, I'll suggest it first." : "I'll suggest something else first next time.")
                    .font(.lead).foregroundStyle(Ink.soft).multilineTextAlignment(.center).padding(.top, 10)
            } else if asking {
                Text("Did that help a little?").font(.hero).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            } else { activity }
            Spacer(minLength: 8)
            footer.padding(.horizontal, Gap.side).padding(.bottom, 12)
        }
        .foregroundStyle(Ink.cream)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { DayBackground().ignoresSafeArea() }
        .animation(.settle, value: asking).animation(.settle, value: answered)
    }

    @ViewBuilder private var activity: some View {
        switch ease {
        case .recall: recall
        case .breathe: breathing
        case .outside:
            words("Just ten minutes", "Leave the phone in your pocket. Around the block is plenty.")
            TimelineView(.periodic(from: start, by: 1)) { t in
                let left = max(0, 600 - Int(t.date.timeIntervalSince(start)))
                Text(String(format: "%d:%02d", left / 60, left % 60)).font(.system(size: 60, weight: .medium, design: .rounded).monospacedDigit()).padding(.top, 36)
            }
        case .reach:
            words("You don't have to explain", "A hello is enough. Change anything you like.")
            TextField("", text: $words, axis: .vertical).textFieldStyle(.plain).font(.lead).lineLimit(2 ... 5).focused($typing)
                .padding(18).background(Ink.raised, in: .rect(cornerRadius: 20)).padding(.horizontal, Gap.side).padding(.top, 24)
                .accessibilityLabel("Your message")
                .onAppear { if words.isEmpty { words = "Hey \(store.someone?.name ?? ""), rough day. Nothing to fix, I just wanted to say hi." } }
        case .write:
            words("Leave it here", "Write what keeps looping. You can come back to it in the daylight.")
            TextField("", text: $words, prompt: Text("What's looping is...").foregroundStyle(Ink.faint), axis: .vertical)
                .textFieldStyle(.plain).font(.lead).lineLimit(3 ... 7).focused($typing)
                .padding(18).background(Ink.raised, in: .rect(cornerRadius: 20)).padding(.horizontal, Gap.side).padding(.top, 24)
                .accessibilityLabel("What keeps looping")
        }
    }
    private func words(_ title: String, _ line: String) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.hero).accessibilityAddTraits(.isHeader)
            Text(line).font(.lead).foregroundStyle(Ink.soft)
        }
        .multilineTextAlignment(.center).padding(.horizontal, Gap.side)
    }

    /// Their own journal, read back to them when they have forgotten it.
    @ViewBuilder private var recall: some View {
        let days = store.goodDays
        if !days.isEmpty {
            let e = days[page % days.count]
            VStack(spacing: 0) {
                sun.frame(width: 120, height: 120)
                Text("You wrote this").font(.hero).padding(.top, 22).accessibilityAddTraits(.isHeader)
                Text(When.long(e.at)).font(.lead).foregroundStyle(Ink.soft).padding(.top, 6)
                Text(e.text).font(.journal).lineSpacing(5).foregroundStyle(Ink.paperInk).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(22).background(Ink.paper, in: .rect(cornerRadius: 22))
                    .shadow(color: Color(hex: 0x7A4A1E).opacity(0.14), radius: 16, y: 6)
                    .padding(.top, 26).id(page).transition(.opacity)
                if days.count > 1 { TextAction(title: "Another one") { Haptic.tap(); withAnimation(.settle) { page += 1 } }.padding(.top, 10) }
            }
            .padding(.horizontal, Gap.side)
        }
    }
    private var sun: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Ink.peach.opacity(0.55), Ink.peach.opacity(0)], center: .center, startRadius: 20, endRadius: 60))
            Circle().fill(LinearGradient(colors: [Color(hex: 0xFFE08A), Color(hex: 0xFFAE5C)], startPoint: .top, endPoint: .bottom)).padding(30)
        }
        .accessibilityHidden(true)
    }

    /// Four in, six out, for a minute.
    private var breathing: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { t in
            let s = t.date.timeIntervalSince(start), phase = s.truncatingRemainder(dividingBy: 10), breathIn = phase < 4
            let k = breathIn ? phase / 4 : 1 - (phase - 4) / 6, size = 0.5 - 0.5 * cos(.pi * k)
            VStack(spacing: 44) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [Ink.peach.opacity(0.5), Ink.peach.opacity(0)], center: .center, startRadius: 40, endRadius: 140)).scaleEffect(still ? 1 : 0.7 + size * 0.5)
                    Circle().fill(LinearGradient(colors: [Color(hex: 0xFFE08A), Color(hex: 0xFFAE5C)], startPoint: .top, endPoint: .bottom)).scaleEffect(still ? 0.5 : 0.34 + size * 0.28)
                }
                .frame(width: 280, height: 280).accessibilityHidden(true)
                Text(breathIn ? "Breathe in" : "And slowly out").font(.hero).contentTransition(.opacity).animation(.easeInOut(duration: 0.5), value: breathIn)
            }
            .onChange(of: s >= 60) { _, over in if over { finish() } }
        }
    }

    @ViewBuilder private var footer: some View {
        if answered != nil { PrimaryButton(title: store.lateHour ? "Good night" : "Done", action: close) }
        else if asking {
            Pair { QuietButton(title: "Not really") { answer(false) } } second: { PrimaryButton(title: "A little, yes") { answer(true) } }
        } else if ease == .reach {
            VStack(spacing: 4) {
                ShareLink(item: words) {
                    Text("Send it myself").font(.lead).foregroundStyle(Ink.onPeach).frame(maxWidth: .infinity, minHeight: 56).background(Ink.peach, in: .rect(cornerRadius: 16))
                }
                .buttonStyle(.plain).disabled(blank)
                QuietButton(title: "Done", action: finish)
            }
        } else if ease == .write {
            PrimaryButton(title: "Leave it here") {
                typing = false
                if !blank { Task { await keep() } }
            }
            .disabled(blank)
        } else if ease == .recall { PrimaryButton(title: "That was a good one", action: finish) }
        else { QuietButton(title: "I'm done", action: finish) }
    }
    private var blank: Bool { words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Goes the same way as anything else they say: kept as a moment, and checked for danger first.
    private func keep() async {
        let text = words
        finish()
        store.keepMoment(text)
        await store.say(text)
    }
    private func finish() { Haptic.soft(); asking = true }
    private func answer(_ yes: Bool) { Haptic.success(); store.tried(ease, helped: yes); answered = yes }
}
