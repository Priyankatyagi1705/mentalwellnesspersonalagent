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

/// Who does what, whether it is live, and the last thing it really did.
@MainActor struct MadeWithSheet: View {
    @Environment(Store.self) private var store
    @State private var health: Health?
    @State private var deeds: [Deed] = []
    @State private var checked = false
    @State private var shown = 0
    private struct Partner { var key: String; var name: String; var icon: String; var job: String }
    private let all: [Partner] = [
        .init(key: "fly", name: "Fly.io Sprite", icon: "server.rack", job: "Your agent's own computer. It keeps working when the app is closed."),
        .init(key: "openrouter", name: "OpenRouter", icon: "brain", job: "Thinks: finds the pattern and plans ahead."),
        .init(key: "deepgram", name: "Deepgram", icon: "waveform", job: "Hears your voice notes and talks back."),
        .init(key: "pinecone", name: "Pinecone", icon: "clock.arrow.circlepath", job: "Remembers past nights that felt like this one."),
        .init(key: "sky", name: "Open-Meteo", icon: "sunset", job: "Checks the sky before suggesting a walk."),
        .init(key: "box", name: "Box", icon: "archivebox", job: "Keeps your own copy, only when you ask."),
        .init(key: "workos", name: "WorkOS", icon: "person.badge.key", job: "Signs you in."),
    ]
    /// Anything switched off is left out, not shown as a promise.
    private var partners: [Partner] { all.filter { health == nil ? $0.key != "workos" : status($0.key) != "Off" } }

    var body: some View {
        SheetBody {
            Text("How Companion works").font(.title).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(partners.enumerated()), id: \.element.key) { i, p in
                    let s = i < shown || !checked || health == nil ? status(p.key) : "Checking"
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: p.icon).font(.system(size: 17)).foregroundStyle(Ink.peachText).frame(width: 26, height: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.copy.weight(.semibold))
                            Text(p.job).font(.small).foregroundStyle(Ink.soft)
                            if s == "Live", let did = did(p.key) { Text(did).font(.small.weight(.medium)).foregroundStyle(Ink.peachText).transition(.opacity) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        HStack(spacing: 6) {
                            if s == "Live" { Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(Ink.peachText) }
                            Text(s).font(.small.weight(.semibold)).foregroundStyle(s == "Live" ? Ink.peachText : Ink.soft)
                        }
                        .frame(minHeight: 24)
                    }
                    .padding(.vertical, 11).accessibilityElement(children: .combine)
                    if p.key != partners.last?.key { Rectangle().fill(Ink.line.opacity(0.7)).frame(height: 1).padding(.leading, 40) }
                }
            }
            .padding(.top, 10)
            if partners.contains(where: { status($0.key) == "Local" }) {
                Text("Local means a built-in stand-in is doing that job.").font(.small).foregroundStyle(Ink.soft).padding(.top, 12)
            }
        }
        .task {
            async let h = store.checkHealth(), d = store.recentActivity()
            (health, deeds) = await (h, d); checked = true
            for _ in all { try? await Task.sleep(for: .seconds(0.45)); withAnimation(.settle) { shown += 1 } }
        }
    }
    private func status(_ key: String) -> String {
        guard let health else { return checked ? "Offline" : "Checking" }
        if key == "fly" { return health.sprite == nil ? "Local" : "Live" }
        return (health.partners?[key] ?? "off").capitalized
    }
    /// From the agent's own log, so it can only say what happened.
    private func did(_ key: String) -> String? {
        if key == "fly" {
            let n = deeds.filter { $0.partner == "sprite" }.count
            return n > 0 ? "Just ran \(n) steps there" : nil
        }
        let mine = deeds.filter { $0.partner == (key == "sky" ? "open-meteo" : key) && $0.status == "live" && $0.ok != false }
        guard let last = mine.first else { return nil }
        let took = last.ms.map { ", in \(String(format: "%.1f", max(0.1, Double($0) / 1000))) seconds" } ?? ""
        switch key {
        case "openrouter": return "Just thought \(mine.count) \(mine.count == 1 ? "time" : "times")"
        case "deepgram":
            guard let heard = mine.first(where: { $0.tool == "listen" }) else { return "Just spoke\(took)" }
            return "Just understood your voice" + (heard.ms.map { ", in \(String(format: "%.1f", max(0.1, Double($0) / 1000))) seconds" } ?? "")
        case "pinecone": return "Just searched your moments\(took)"
        case "sky": return "Just checked the forecast\(took)"
        case "box": return "Just saved your copy\(took)"
        default: return nil
        }
    }
}
