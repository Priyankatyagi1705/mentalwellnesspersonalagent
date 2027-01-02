import SwiftUI

/// The You tab: everything it knows, what each thing is for, and a way to delete it.
@MainActor struct MemoryScreen: View {
    @Environment(Store.self) private var store
    /// Inside the You tab there is nowhere to go back to.
    var embedded = false
    @State private var going: Set<String> = []
    @State private var confirming = false
    @State private var madeWith = false
    @State private var loaded = false      // so it never says "Nothing" before it has looked

    /// What each group is, and what it's used for, in words anyone would understand.
    private let order: [(kind: String, title: String, use: String)] = [
        ("source", "Connected data", "What Companion has read. Delete one and it stops being used."),
        ("pattern", "Patterns it noticed", "Used to know which evenings to get ready for."),
        ("helps", "What helps you", "Used to choose ideas for a harder evening."),
        ("person", "Your people", "Used to suggest who to ask. Nothing is sent without your okay."),
        ("preference", "How you like it", "Learned from your check-ins, so the next plan fits better."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !embedded { TopBar { store.go(.home) } }
                Text(store.name.isEmpty ? "You" : store.name).font(.hero).accessibilityAddTraits(.isHeader)
                Text("Everything Companion knows about you. You can delete any of it.").font(.copy).foregroundStyle(Ink.soft)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                ProblemNote { await store.loadMemories() }.padding(.top, 14)
                if !loaded, store.memories.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                } else if store.memories.isEmpty, store.problem == nil {
                    Panel {
                        Text("Nothing saved").font(.lead)
                        Text("When you connect something, it will show up here.").font(.small).foregroundStyle(Ink.soft).padding(.top, 2)
                    }
                    .padding(.top, 20)
                }
                ForEach(groups, id: \.title) { g in
                    Text(g.title).font(.lead).padding(.top, 26).accessibilityAddTraits(.isHeader)
                    if !g.use.isEmpty {
                        Text(g.use).font(.small).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                    }
                    Panel(padding: 0) {
                        ForEach(g.items) { m in
                            row(m)
                            if m.id != g.items.last?.id { Rectangle().fill(Ink.line.opacity(0.7)).frame(height: 1).padding(.leading, 52) }
                        }
                    }
                    .padding(.top, 10)
                }
                Panel(padding: 0) {
                    action("Connect more data", "plus.circle") { store.go(.connect) }
                    Rectangle().fill(Ink.line.opacity(0.7)).frame(height: 1).padding(.leading, 52)
                    action("How Companion works", "info.circle") { madeWith = true }
                    if !store.memories.isEmpty {
                        Rectangle().fill(Ink.line.opacity(0.7)).frame(height: 1).padding(.leading, 52)
                        action("Delete everything", "trash", tint: Ink.hardText) { confirming = true }
                    }
                }
                .padding(.top, 28)
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 28)
            .frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
            .animation(.settle, value: store.memories)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(Ink.cream)
        .background(Ink.night.ignoresSafeArea())
        .task { await store.loadMemories(); loaded = true }
        .confirmationDialog("Delete everything?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { Task { await wipe() } }
            Button("Keep it", role: .cancel) {}
        } message: { Text("What Companion read, what it noticed and what helped will all be deleted. This can't be undone.") }
        .sheet(isPresented: $madeWith) { MadeWithSheet() }
    }

    private var groups: [(title: String, use: String, items: [Memory])] {
        let known = Set(order.map(\.kind))
        var out = order.map { o in (title: o.title, use: o.use, items: store.memories.filter { $0.kind == o.kind }) }
        out.append((title: "Also", use: "", items: store.memories.filter { !known.contains($0.kind) }))
        return out.filter { !$0.items.isEmpty }
    }
    private func icon(_ m: Memory) -> String {
        switch m.kind {
        case "pattern": "chart.bar"
        case "person": "person"
        case "helps": "heart"
        case "preference": "slider.horizontal.3"
        default: SourceIcon.name(m.id.split(separator: ":").last.map(String.init)?.replacingOccurrences(of: "source-", with: "") ?? "")
        }
    }
    private func row(_ m: Memory) -> some View {
        let gone = going.contains(m.id)
        return HStack(spacing: 12) {
            Image(systemName: icon(m)).font(.system(size: 16)).foregroundStyle(Ink.soft).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.title).font(.copy.weight(.medium))
                if !m.detail.isEmpty { Text(m.detail).font(.small).foregroundStyle(Ink.soft) }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Button { Task { await forget(m) } } label: { Image(systemName: "trash").font(.system(size: 15)).target() }
                .buttonStyle(.plain).foregroundStyle(Ink.faint).disabled(gone)
                .accessibilityLabel("Delete \(m.title)")
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 8).frame(minHeight: 56)
        .opacity(gone ? 0.25 : 1)
    }
    private func action(_ title: String, _ icon: String, tint: Color = Ink.cream, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16)).frame(width: 24)
                Text(title).font(.copy.weight(.medium))
                Spacer()
            }
            .foregroundStyle(tint).padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private func forget(_ m: Memory) async {
        Haptic.soft()
        withAnimation(.easeOut(duration: 0.25)) { _ = going.insert(m.id) }
        await store.forget(m)
        withAnimation(.settle) { _ = going.remove(m.id) }
    }
    private func wipe() async {
        Haptic.success()
        withAnimation(.easeOut(duration: 0.3)) { going = Set(store.memories.map(\.id)) }
        await store.forgetEverything()
        going = []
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
            Text("How Companion works").font(.title).accessibilityAddTraits(.isHeader)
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
