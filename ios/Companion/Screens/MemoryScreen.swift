import SwiftUI

/// Everything it knows, where it came from, and a forget that really looks like forgetting.
@MainActor struct MemoryScreen: View {
    @Environment(Store.self) private var store
    @State private var going: Set<String> = []
    @State private var confirming = false
    @State private var madeWith = false

    private let order: [(kind: String, title: String)] = [("pattern", "What I noticed"), ("person", "Your people"), ("helps", "What helps"),
                                                           ("preference", "How you like it"), ("source", "What I've read")]

    var body: some View {
        Page {
            TopBar { store.go(.home) }
            HeadRow(text: "What I know about you", support: "Forget any of it, for good.", mood: going.isEmpty ? .calm : .sleepy)
            if store.memories.isEmpty, store.problem == nil {
                Text("Nothing. A clean page.").font(.lead).foregroundStyle(Ink.soft).padding(.top, 28)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(groups, id: \.title) { g in
                    Text(g.title).font(.lead).padding(.top, 26).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 8) { ForEach(g.items) { row($0) } }
                }
            }
            .animation(.settle, value: store.memories)
        } footer: {
            ProblemNote { await store.loadMemories() }
            if store.memories.isEmpty { QuietButton(title: "Made with") { madeWith = true } }
            else {
                Pair {
                    QuietButton(title: "Made with") { madeWith = true }
                } second: {
                    QuietButton(title: "Forget everything") { confirming = true }
                }
            }
        }
        .task { await store.loadMemories() }
        .confirmationDialog("Forget everything?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Forget everything", role: .destructive) { Task { await wipe() } }
            Button("Keep it", role: .cancel) {}
        } message: { Text("What I read, what I noticed and what helped will all be deleted. This can't be undone.") }
        .sheet(isPresented: $madeWith) { MadeWithSheet() }
    }

    private var groups: [(title: String, items: [Memory])] {
        let known = Set(order.map(\.kind))
        var out = order.map { o in (title: o.title, items: store.memories.filter { $0.kind == o.kind }) }
        out.append((title: "Also", items: store.memories.filter { !known.contains($0.kind) }))
        return out.filter { !$0.items.isEmpty }
    }
    private func row(_ m: Memory) -> some View {
        let gone = going.contains(m.id)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Scatter(text: m.title, gone: gone).font(.lead)
                if !m.detail.isEmpty { Scatter(text: m.detail, gone: gone).font(.small).foregroundStyle(Ink.soft) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { Task { await forget(m) } } label: { Text("Forget").font(.copy.weight(.semibold)).target() }
                .buttonStyle(.plain).foregroundStyle(Ink.soft).opacity(gone ? 0 : 1).disabled(gone)
                .accessibilityLabel("Forget \(m.title)")
        }
        .padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 12)
        .background(Ink.card.opacity(gone ? 0 : 1), in: .rect(cornerRadius: 22))
        .transition(.opacity)
    }
    private func forget(_ m: Memory) async {
        Haptic.soft()
        withAnimation(.easeIn(duration: 0.9)) { _ = going.insert(m.id) }
        try? await Task.sleep(for: .seconds(0.85))
        await store.forget(m)
        withAnimation(.settle) { _ = going.remove(m.id) }
    }
    private func wipe() async {
        Haptic.success()
        for m in store.memories { withAnimation(.easeIn(duration: 0.9)) { _ = going.insert(m.id) }; try? await Task.sleep(for: .seconds(0.09)) }
        try? await Task.sleep(for: .seconds(0.9))
        await store.forgetEverything()
        going = []
    }
}

/// Words that come loose and drift off like dandelion seeds.
@MainActor struct Scatter: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var text: String
    var gone: Bool
    var body: some View {
        let words = text.split(separator: " ").map(String.init)
        Flow(spacing: 0) {
            ForEach(Array(words.enumerated()), id: \.offset) { i, w in
                let r = Double((i * 73 + w.count * 31) % 100) / 100
                Text(w + (i == words.count - 1 ? "" : " "))
                    .blur(radius: gone ? 7 : 0).opacity(gone ? 0 : 1)
                    .offset(x: gone && !still ? 30 + r * 70 : 0, y: gone && !still ? -20 - r * 60 : 0)
                    .rotationEffect(.degrees(gone && !still ? r * 50 - 15 : 0))
                    .animation(.easeIn(duration: 0.55).delay(gone ? Double(i) * 0.05 : 0), value: gone)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

/// For the judges: who does what, and whether it is live right now.
@MainActor struct MadeWithSheet: View {
    @Environment(Store.self) private var store
    @State private var health: Health?
    @State private var checked = false
    private let partners: [(key: String, name: String, job: String)] = [
        ("fly", "Fly.io Sprites", "Where the agent lives and wakes up"), ("openrouter", "OpenRouter", "The thinking"),
        ("deepgram", "Deepgram", "Listening and speaking"), ("pinecone", "Pinecone", "Finding nights like this one"),
        ("box", "Box", "Your own copy"), ("workos", "WorkOS", "Sign in"), ("sky", "Open-Meteo", "Sunset and clouds"),
    ]
    var body: some View {
        SheetBody {
            Text("Made with").font(.title).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(partners, id: \.key) { p in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) { Text(p.name).font(.lead); Text(p.job).font(.small).foregroundStyle(Ink.soft) }
                        Spacer(minLength: 8)
                        let s = status(p.key)
                        Text(s).font(.copy.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 34)
                            .background(s == "Live" ? Ink.leaf : Ink.raised, in: .capsule)
                    }
                    .padding(.vertical, 10).accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 14)
            Text("Local means a built-in stand-in is doing that job.").font(.small).foregroundStyle(Ink.soft).padding(.top, 12)
        }
        .task { health = await store.checkHealth(); checked = true }
    }
    private func status(_ key: String) -> String {
        guard let health else { return checked ? "Offline" : "Checking" }
        if key == "fly" { return health.sprite == nil ? "Local" : "Live" }
        return (health.partners?[key] ?? "off").capitalized
    }
}
