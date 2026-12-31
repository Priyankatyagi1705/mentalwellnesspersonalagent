import SwiftUI

/// The person's own people, places, music and food. Everything later is built from these.
@MainActor struct HelpsScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var size
    @State private var picked: Set<String> = []
    @State private var own: [Help] = []
    @State private var saved: [Help] = []
    @State private var adding = false

    var body: some View {
        Page {
            SetupBar(step: 2) { store.go(.connect) }
            HeadRow(text: "What helps on a bad night?", support: "Pick as many as you like.", mood: picked.isEmpty ? .curious : .happy)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: size.isAccessibilitySize ? 1 : 2), spacing: 10) {
                ForEach(Array(choices.enumerated()), id: \.element.id) { i, h in
                    HelpTile(help: h, selected: picked.contains(h.id)) { toggle(h.id) }
                        .reveal(0.05 + Double(min(i, 9)) * 0.04)
                }
            }
            .padding(.top, 18)
            QuietButton(title: "Add your own") { adding = true }.padding(.top, 14)
        } footer: {
            if picked.isEmpty { QuietButton(title: "Skip for now", action: next) } else {
                PrimaryButton(title: picked.count == 1 ? "This one helps" : "These \(Count.word(picked.count).lowercased()) help", action: next)
            }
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
        store.go(.rules)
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
        case "person", "meal", "call": Ink.peach
        case "place", "sunset", "leave", "show": Ink.sun
        case "music", "shower", "write": Ink.sky
        case "food", "walk", "move": Ink.leaf
        default: Ink.lilac
        }
    }
}

/// A checkbox tile. The square box, always visible, says "more than one".
@MainActor private struct HelpTile: View {
    var help: Help
    var selected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Image(systemName: HelpsScreen.icon(help.kind)).font(.system(size: 18, weight: .semibold))
                        .frame(width: 42, height: 42)
                        .background(selected ? Ink.card : HelpsScreen.tint(help.kind), in: .circle)
                    Spacer(minLength: 0)
                    CheckBox(on: selected)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(help.title).font(.lead).lineLimit(2)
                    Text(help.detail).font(.small).foregroundStyle(selected ? Ink.cream : Ink.soft).lineLimit(2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 116, maxHeight: .infinity, alignment: .topLeading)
            .background(selected ? HelpsScreen.tint(help.kind) : Ink.card, in: .rect(cornerRadius: 24))
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(SquishStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(help.title). \(help.detail)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
    }
}
