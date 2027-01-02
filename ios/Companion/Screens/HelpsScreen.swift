import SwiftUI

/// The person's own people, places, music and food. Everything later is built from these.
@MainActor struct HelpsScreen: View {
    @Environment(Store.self) private var store
    @State private var picked: Set<String> = []
    @State private var own: [Help] = []
    @State private var saved: [Help] = []
    @State private var adding = false

    var body: some View {
        Page(plain: true) {
            SetupBar(step: 2) { store.go(.connect) }
            Headline(text: "What helps on a hard evening?").padding(.top, 8)
            Text("Companion builds its ideas from these. Pick as many as you like.")
                .font(.copy).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            Panel(padding: 0) {
                ForEach(choices) { h in
                    row(h)
                    Rectangle().fill(Ink.line.opacity(0.6)).frame(height: 1).padding(.leading, 58)
                }
                Button { adding = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "plus").font(.system(size: 17, weight: .medium)).frame(width: 28)
                        Text("Add your own").font(.copy.weight(.semibold))
                        Spacer()
                    }
                    .foregroundStyle(Ink.peachText).padding(.horizontal, 16).frame(minHeight: 56).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 18)
            Text("What you can count on").font(.lead).padding(.top, 28).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                promise("hand.raised", "It asks before it does anything.")
                promise("bell", "It checks in around the times that matter, never late at night. Your lock screen shows no names and no feelings.")
                promise("phone", store.signals.trusted.map { "If you're in danger, it shows 988 and \($0.name)." } ?? "If you're in danger, it shows 988 right away.")
                promise("cross.case", "It's a companion, not a therapist.")
            }
            .padding(.top, 12)
        } footer: {
            PrimaryButton(title: picked.isEmpty ? "Skip and continue" : "Continue", action: next)
        }
        .task {
            // Already answered: show the answers lighting up one by one.
            saved = store.signals.helps
            own = saved.filter { $0.kind == "custom" }
            for h in saved {
                try? await Task.sleep(for: .seconds(0.35))
                withAnimation(.settle) { _ = picked.insert(h.id) }
                Haptic.tap()
            }
        }
        .onChange(of: store.heard) { _, words in if adding, !words.isEmpty { add(words) } }
        .sheet(isPresented: $adding) {
            WordsSheet(title: "What helps you?", hint: "Anything at all", examples: ["A long shower", "Cooking", "Old movies"],
                       send: "Add it", submit: add)
        }
    }

    private var choices: [Help] {
        let answered = saved.filter { h in h.kind != "custom" && !Self.ideas.contains { $0.id == h.id } }
        if !answered.isEmpty {
            // What they already chose comes first, so nothing picked hides below.
            let before = Set(saved.map(\.id))
            return answered + Self.ideas.filter { before.contains($0.id) } + own + Self.ideas.filter { !before.contains($0.id) }
        }
        let s = store.signals
        var out: [Help] = s.people.filter(\.trusted).prefix(2).map { .init(id: "person-\($0.id)", title: $0.name, detail: $0.relation, kind: "person") }
        let food = ["food", "restaurant", "cafe", "thai"]
        func isFood(_ p: Place) -> Bool { food.contains { p.kind.lowercased().contains($0) } }
        out += s.places.filter { !isFood($0) }.prefix(2).map { .init(id: "place-\($0.id)", title: $0.name, detail: "\($0.driveMinutes) minutes away", kind: "place") }
        out += s.playlists.filter { $0.sharedWith == nil }.prefix(1).map { .init(id: "music-\($0.id)", title: $0.name, detail: "Your playlist", kind: "music") }
        out += s.places.filter(isFood).prefix(1).map { .init(id: "food-\($0.id)", title: $0.name, detail: "\($0.driveMinutes) minutes away", kind: "food") }
        if !out.contains(where: { $0.kind == "person" }) { out.insert(.init(id: "person", title: "A friend", detail: "Someone easy to be around", kind: "person"), at: 0) }
        if !out.contains(where: { $0.kind == "place" }) { out.append(.init(id: "place", title: "Getting outside", detail: "Even ten minutes", kind: "place")) }
        if !out.contains(where: { $0.kind == "music" }) { out.append(.init(id: "music", title: "Music", detail: "The right songs", kind: "music")) }
        return out + Self.ideas + own
    }
    /// Small things that help many people. None of them is advice; the person decides.
    static let ideas: [Help] = [
        .init(id: "idea-call", title: "A phone call", detail: "Not a text", kind: "call"),
        .init(id: "idea-walk", title: "A walk", detail: "Even ten minutes", kind: "walk"),
        .init(id: "idea-show", title: "A funny show", detail: "One I know by heart", kind: "show"),
        .init(id: "idea-cook", title: "Cooking", detail: "Something easy", kind: "food"),
        .init(id: "idea-shower", title: "A hot shower", detail: "Long one", kind: "shower"),
        .init(id: "idea-move", title: "Moving my body", detail: "Gym, yoga, dancing", kind: "move"),
        .init(id: "idea-write", title: "Writing it down", detail: "Just for me", kind: "write"),
        .init(id: "idea-early", title: "An early night", detail: "Phone away", kind: "rest"),
        .init(id: "space", title: "Being left alone", detail: "Sometimes", kind: "space"),
    ]
    private func next() {
        store.setHelps(choices.filter { picked.contains($0.id) })
        Haptic.soft()
        Task {
            // Asked here, right under what it would be used for.
            await store.notifier.ask()
            guard store.stage == .helps else { return }
            store.go(.reading)
            await store.read()
        }
    }
    private func row(_ h: Help) -> some View {
        let on = picked.contains(h.id)
        return Button { toggle(h.id) } label: {
            HStack(spacing: 14) {
                Image(systemName: Self.icon(h.kind)).font(.system(size: 17)).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.title).font(.copy.weight(.semibold))
                    Text(h.detail).font(.small).foregroundStyle(Ink.soft)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                CheckBox(on: on)
            }
            .padding(.horizontal, 16).frame(minHeight: 60).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(h.title). \(h.detail)")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityAction { toggle(h.id) }
    }
    private func promise(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(Ink.peachText).frame(width: 22).accessibilityHidden(true)
            Text(text).font(.small).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func toggle(_ id: String) {
        Haptic.tap()
        withAnimation(.settle) { if picked.remove(id) == nil { picked.insert(id) } }
    }
    private func add(_ words: String) {
        let h = Help(id: "custom-\(UUID().uuidString.prefix(8))", title: words, detail: "You told me", kind: "custom")
        withAnimation(.settle) { own.append(h); picked.insert(h.id) }
        Haptic.success()
    }
    static func icon(_ kind: String) -> String {
        switch kind {
        case "person": "person.2.fill"
        case "call": "phone.fill"
        case "show": "play.tv.fill"
        case "shower": "shower.fill"
        case "move": "figure.dance"
        case "write": "pencil.line"
        case "rest": "bed.double.fill"
        case "place", "walk": "figure.walk"
        case "sunset", "leave": "sun.horizon.fill"
        case "music": "music.note"
        case "food", "meal": "fork.knife"
        case "space": "moon.fill"
        default: "sparkles"
        }
    }
    static func tint(_ kind: String) -> Color {
        switch kind {
        case "person", "meal", "call": Ink.blush
        case "place", "sunset", "leave", "show": Ink.sun
        case "music", "shower", "write": Ink.sky
        case "food", "walk", "move": Ink.leaf
        default: Ink.lilac
        }
    }
}
