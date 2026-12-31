import SwiftUI

/// The person's own people, places, music and food. Everything later is built from these.
@MainActor struct HelpsScreen: View {
    @Environment(Store.self) private var store
    @State private var picked: Set<String> = []
    @State private var own: [Help] = []
    @State private var saved: [Help] = []
    @State private var adding = false

    var body: some View {
        Page {
            HeadRow(text: "What helps on a bad night?", mood: picked.isEmpty ? .curious : .happy)
            VStack(spacing: 10) {
                ForEach(Array(choices.enumerated()), id: \.element.id) { i, h in
                    OptionCard(title: h.title, detail: h.detail, icon: Self.icon(h.kind), tint: Self.tint(h.kind),
                               selected: picked.contains(h.id)) { toggle(h.id) }
                        .reveal(0.08 + Double(i) * 0.07)
                }
                QuietButton(title: "Add your own") { adding = true }.padding(.top, 4)
            }
            .padding(.top, 20)
        } footer: {
            if picked.isEmpty { QuietButton(title: "Skip for now", action: next) } else { PrimaryButton(title: "That's what helps", action: next) }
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
        if saved.contains(where: { $0.kind != "custom" }) { return saved.filter { $0.kind != "custom" } + own }
        let s = store.signals
        var out: [Help] = s.people.filter(\.trusted).prefix(2).map { .init(id: "person-\($0.id)", title: $0.name, detail: $0.relation, kind: "person") }
        let food = ["food", "restaurant", "cafe", "thai"]
        func isFood(_ p: Place) -> Bool { food.contains { p.kind.lowercased().contains($0) } }
        out += s.places.filter { !isFood($0) }.prefix(1).map { .init(id: "place-\($0.id)", title: $0.name, detail: "\($0.driveMinutes) minutes away", kind: "place") }
        out += s.playlists.filter { $0.sharedWith == nil }.prefix(1).map { .init(id: "music-\($0.id)", title: $0.name, detail: "Your playlist", kind: "music") }
        out += s.places.filter(isFood).prefix(1).map { .init(id: "food-\($0.id)", title: $0.name, detail: "\($0.driveMinutes) minutes away", kind: "food") }
        if !out.contains(where: { $0.kind == "person" }) { out.insert(.init(id: "person", title: "A friend", detail: "Someone easy to be around", kind: "person"), at: 0) }
        if !out.contains(where: { $0.kind == "place" }) { out.append(.init(id: "place", title: "Getting outside", detail: "Even ten minutes", kind: "place")) }
        if !out.contains(where: { $0.kind == "music" }) { out.append(.init(id: "music", title: "Music", detail: "The right songs", kind: "music")) }
        out.append(.init(id: "space", title: "Being left alone", detail: "Sometimes", kind: "space"))
        return out + own
    }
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
        case "person", "call": "person.2.fill"
        case "place", "walk": "figure.walk"
        case "sunset", "leave": "sun.horizon.fill"
        case "music": "music.note"
        case "food", "meal": "fork.knife"
        case "space", "rest": "moon.fill"
        default: "sparkles"
        }
    }
    static func tint(_ kind: String) -> Color {
        switch kind {
        case "person", "meal", "call": Ink.peach
        case "place", "sunset", "leave": Ink.sun
        case "music": Ink.sky
        case "food", "walk": Ink.leaf
        default: Ink.lilac
        }
    }
}
