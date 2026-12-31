import SwiftUI

/// The pattern appears as one lit column. What it saw is kept apart from what it thinks.
@MainActor struct InsightScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var lit = false
    @State private var correcting = false
    @State private var open: Bool
    init(open: Bool = false) { _open = State(initialValue: open) }
    /// The headline the person said was wrong, kept while it looks again.
    @State private var old: Insight?

    var body: some View {
        Group {
            if let insight = store.insight {
                ScrollViewReader { scroll in
                    page(insight).onChange(of: open) { _, now in
                        // Bring what just opened into view, so no line waits under the buttons.
                        guard now else { return }
                        Task { try? await Task.sleep(for: .seconds(0.15)); withAnimation(.settle) { scroll.scrollTo("saw", anchor: .top) } }
                    }
                }
            } else { empty }
        }
        .sheet(isPresented: $correcting) {
            WordsSheet(title: "What did I get wrong?", hint: "Say it your way", examples: ["It's not about them", "It starts later", "Those nights were work"],
                       send: "Look again") { words in
                old = store.insight
                Task { await store.correctInsight(words) }
            }
        }
        .onChange(of: store.insight) { before, now in
            guard before != nil, before != now else { return }
            if old == nil { old = before }
            lit = false
            Haptic.success()
            Task { try? await Task.sleep(for: .seconds(0.5)); withAnimation(.easeOut(duration: 1.4)) { lit = true } }
        }
    }

    private func page(_ i: Insight) -> some View {
        let looking = store.working, revised = old != nil && old != i
        return Page {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    if let was = old, looking || revised {
                        Text(was.headline).font(.copy).lineLimit(typeSize.isAccessibilitySize ? nil : 1).strikethrough().foregroundStyle(Ink.soft)
                            .accessibilityLabel("Before: \(was.headline)")
                    }
                    if looking {
                        Text(store.steps.last?.title ?? "Looking again").font(.hero).contentTransition(.opacity)
                    } else {
                        Spoken(text: i.headline).font(.hero).accessibilityAddTraits(.isHeader)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize { Creature(mood: looking ? .curious : revised ? .happy : .calm).frame(width: 84, height: 84).accessibilityHidden(true) }
            }
            PatternGrid(insight: i, revealed: lit)
                .padding(.top, 10)
                .opacity(looking ? 0.35 : 1)
            VStack(alignment: .leading, spacing: 0) {
                Text("What I saw").font(.lead)
                ForEach(Array(shown(i).enumerated()), id: \.element.id) { n, e in
                    fact(e).reveal(open ? 0 : 1 + Double(n) * 0.12)
                }
                if !open {
                    Button { Haptic.soft(); withAnimation(.settle) { open = true } } label: {
                        Label("Your words, and what I think", systemImage: "chevron.down").font(.copy.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, open ? 18 : 6).background(Ink.card, in: .rect(cornerRadius: 26))
            .padding(.top, 10).id("saw").opacity(looking ? 0.35 : 1)
            if open { VStack(alignment: .leading, spacing: 8) {
                Text("What I think").font(.lead)
                Text(i.why).font(.copy)
                Text(sureness(i.confidence)).font(.copy.weight(.semibold))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20).background(Ink.lilac, in: .rect(cornerRadius: 26))
            .padding(.top, 12).opacity(looking ? 0.35 : 1).transition(.opacity.combined(with: .offset(y: 16))) }
        } footer: {
            ProblemNote { await store.confirmInsight() }
            Pair {
                QuietButton(title: "Not quite") { correcting = true }.disabled(looking)
            } second: {
                PrimaryButton(title: looking ? "Looking" : "That's right", busy: looking) {
                    Haptic.success()
                    Task { await store.confirmInsight() }
                }
            }
        }
        .animation(.settle, value: looking)
        .task {
            guard !lit else { return }
            try? await Task.sleep(for: .seconds(0.7))
            Haptic.soft()
            withAnimation(.easeOut(duration: 1.4)) { lit = true }
        }
    }

    private func fact(_ e: Evidence) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: SourceIcon.name(e.source)).font(.system(size: 16, weight: .semibold))
                .frame(width: 38, height: 38).background(Ink.raised, in: .rect(cornerRadius: 13)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(e.fact).font(.copy.weight(.medium)).frame(minHeight: 38, alignment: .leading)
                if open, let q = e.quote, !q.isEmpty {
                    Text(q).font(.journal).lineSpacing(5).foregroundStyle(Ink.paperInk)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Ink.paper, in: .rect(cornerRadius: 8))
                        .accessibilityLabel("You wrote: \(q)")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 10)
    }
    /// At first, one line of evidence from each of three sources. Everything, with the person's own words, is one tap away.
    private func shown(_ i: Insight) -> [Evidence] {
        if open { return i.evidence }
        var seen = Set<String>()
        return Array(i.evidence.filter { seen.insert($0.source).inserted }.prefix(3))
    }
    private func sureness(_ c: String) -> String {
        switch c {
        case "high": "I'm pretty sure about this one."
        case "medium": "I'm fairly sure, but you'd know better."
        default: "This is a guess. I don't have much to go on yet."
        }
    }
    private var empty: some View {
        Page {
            Creature(mood: .calm).frame(width: 180, height: 180).padding(.top, 40).accessibilityHidden(true)
            Headline(text: "No pattern yet", support: "That's fine. I'll keep looking, or you can share a little more.").padding(.top, 20)
        } footer: {
            ProblemNote { await store.read() }
            PrimaryButton(title: "Share a little more") { store.go(.connect) }
            QuietButton(title: "Go home") { store.go(.home) }
        }
    }
}
