import SwiftUI
import UniformTypeIdentifiers

/// What it may read. A plain checklist: a checked box is on, an empty one is off, and all of them start empty.
@MainActor struct ConnectScreen: View {
    @Environment(Store.self) private var store
    @State private var importing = false
    @State private var waiting: [SourceKind] = []
    @State private var work: Task<Void, Never>?
    @State private var updating: Set<SourceKind> = []

    private struct Source { var kind: SourceKind; var name: String; var why: String; var job: String }
    private let sources: [Source] = [
        .init(kind: .messages, name: "Messages", why: "One chat that you choose", job: "Finds late-night texts"),
        .init(kind: .health, name: "Sleep", why: "How long you slept each night", job: "Finds your short nights"),
        .init(kind: .journal, name: "Journal", why: "What you've written", job: "Finds heavy days, in your words"),
        .init(kind: .calendar, name: "Calendar", why: "When your evenings are free", job: "Finds evenings that went quiet"),
        .init(kind: .notes, name: "Notes", why: "Thoughts you've jotted down", job: "Adds what was on your mind"),
        .init(kind: .music, name: "Music", why: "Your playlists", job: "Picks songs you already love"),
        .init(kind: .location, name: "Location", why: "Places close to you", job: "Finds a good place to walk"),
    ]
    private var count: Int { sources.filter { store.connected.contains($0.kind) }.count }

    var body: some View {
        Page(plain: true) {
            SetupBar(step: 1) { store.go(.welcome) }
            Headline(text: "Connect your data").padding(.top, 8)
            Text("Companion reads only what you check. You can disconnect or delete it at any time.")
                .font(.copy).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            HStack {
                Text(count == 0 ? "None selected" : "\(count) of \(sources.count) selected")
                    .font(.small).foregroundStyle(Ink.soft).contentTransition(.numericText())
                Spacer()
                Button(allOn ? "Clear all" : "Select all") { allOn ? available.forEach(store.turnOff) : turnOnAll() }
                    .font(.small.weight(.semibold)).buttonStyle(.plain).foregroundStyle(Ink.cream).target()
                    .disabled(!waiting.isEmpty)
            }
            .padding(.top, 16)
            VStack(spacing: 0) {
                ForEach(sources, id: \.kind) { s in
                    row(s)
                    if s.kind != sources.last?.kind { Rectangle().fill(Ink.line.opacity(0.6)).frame(height: 1).padding(.leading, 58) }
                }
            }
            .background(Ink.card, in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.line.opacity(0.7)) }
        } footer: {
            ProblemNote(retryTitle: "Okay") {}
            if count == 0 { Text("Select at least one to continue.").font(.small).foregroundStyle(Ink.soft) }
            PrimaryButton(title: "Continue", busy: !waiting.isEmpty || !updating.isEmpty) { store.go(.helps) }.disabled(count == 0)
        }
        .animation(.easeOut(duration: 0.2), value: store.connected)
        .sheet(isPresented: $importing) { ImportChatSheet() }
        .onChange(of: store.connected) { old, new in
            let fresh = sources.map(\.kind).filter { new.contains($0) && !old.contains($0) }
            guard !fresh.isEmpty else { return }
            Haptic.tap()
            // A moment to take it in: the row says so, then gets its check.
            fresh.forEach { kind in
                updating.insert(kind)
                Task { try? await Task.sleep(for: .seconds(kind == .messages ? 2.2 : 1.5)); withAnimation(.settle) { _ = updating.remove(kind) } }
            }
        }
    }

    /// "Select all". The chat still has to be picked, so that comes last.
    private var available: [SourceKind] {
        sources.map(\.kind).filter { store.sampleMode || ![.journal, .notes, .music].contains($0) }
    }
    private var allOn: Bool { available.allSatisfy(store.connected.contains) }
    private func turnOnAll() {
        for kind in available where kind != .messages { enqueue(kind) }
        Task {
            await work?.value
            if !store.connected.contains(.messages) { importing = true }
        }
    }
    /// One at a time, in the order they were tapped, so no tap is lost.
    private func enqueue(_ kind: SourceKind) {
        guard !store.connected.contains(kind), !waiting.contains(kind) else { return }
        waiting.append(kind)
        let before = work
        work = Task { await before?.value; await store.connect(kind); waiting.removeAll { $0 == kind } }
    }

    private func row(_ s: Source) -> some View {
        let on = store.connected.contains(s.kind)
        let busy = waiting.contains(s.kind) || updating.contains(s.kind)
        return Button { toggle(s.kind, on) } label: {
            HStack(spacing: 14) {
                Image(systemName: SourceIcon.name(s.kind == .health ? "sleep" : s.kind.rawValue))
                    .font(.system(size: 18, weight: .regular)).foregroundStyle(Ink.cream).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(s.name).font(.copy.weight(.semibold))
                        if on, !busy, let got = store.received(s.kind) { Text(s.kind == .messages ? got.replacingOccurrences(of: " messages with", with: " with") : got).font(.small).foregroundStyle(Ink.soft).transition(.opacity) }
                    }
                    if busy { UpdatingBar().transition(.opacity) }
                    else { Text(on ? s.job : s.why).font(.small).foregroundStyle(on ? Ink.peachText : Ink.soft) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if busy { ProgressView().controlSize(.small).frame(width: 26, height: 26) } else { CheckBox(on: on) }
            }
            .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 62).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(busy)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(s.name). \(s.why)")
        .accessibilityValue(busy ? "Updating" : on ? "Selected. \(store.received(s.kind) ?? ""). \(s.job)" : "Not selected")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { toggle(s.kind, on) }
    }
    private func toggle(_ kind: SourceKind, _ on: Bool) {
        if on { Haptic.tap(); store.turnOff(kind); return }
        if kind == .messages { importing = true; return }
        enqueue(kind)
    }
}

/// "Updating", with a light that keeps moving until it's done.
private struct UpdatingBar: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Updating").font(.small).foregroundStyle(Ink.peachText)
            TimelineView(.animation(paused: still)) { t in
                let k = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.1) / 1.1
                GeometryReader { g in
                    Capsule().fill(Ink.peach).frame(width: g.size.width * 0.35).offset(x: still ? 0 : g.size.width * (k * 1.35 - 0.35))
                }
                .background(Ink.line).clipShape(.capsule)
            }
            .frame(width: 150, height: 4)
        }
    }
}

/// One chat comes in, and only that one.
@MainActor struct ImportChatSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var picked: String?
    @State private var busy = false
    @State private var picking = false
    private let chats = ["Sam", "Maya", "Mom", "Work group"]
    init(picked: String? = nil) { _picked = State(initialValue: picked) }
    private var offered: [String] { store.sampleMode ? chats : [] }

    var body: some View {
        SheetBody {
            Text("Choose one chat").font(.title).accessibilityAddTraits(.isHeader)
            Text("Companion reads only this chat, never the others.").font(.copy).foregroundStyle(Ink.soft).padding(.top, 6)
            VStack(spacing: 0) {
                ForEach(offered, id: \.self) { chat in
                    let on = picked == chat
                    Button { Haptic.tap(); withAnimation(.easeOut(duration: 0.15)) { picked = chat } } label: {
                        HStack {
                            Text(chat).font(.copy.weight(on ? .semibold : .regular))
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 24)).foregroundStyle(on ? Ink.cream : Ink.faint)
                        }
                        .padding(.horizontal, 16).frame(minHeight: 54).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(busy)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    if chat != offered.last { Rectangle().fill(Ink.line.opacity(0.6)).frame(height: 1).padding(.leading, 16) }
                }
            }
            .overlay { if !offered.isEmpty { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.line) } }
            .padding(.top, 18)
            if store.sampleMode {
                PrimaryButton(title: picked.map { "Connect chat with \($0)" } ?? "Connect chat", busy: busy) {
                    guard let picked else { return }
                    run { await store.importChat(named: picked) }
                }
                .disabled(picked == nil)
                .padding(.top, 20)
                Text("These are sample chats.")
                    .font(.small).foregroundStyle(Ink.soft).frame(maxWidth: .infinity).padding(.top, 12)
            } else {
                Text("In WhatsApp, open the chat, tap its name, then Export chat.").font(.lead).fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Choose the file", busy: busy) { picking = true }.padding(.top, 20)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText, .text, .zip]) { result in
            if case .success(let url) = result { run { await store.importChatFile(url) } }
        }
    }
    private func run(_ work: @escaping () async -> Void) {
        busy = true
        Task { await work(); busy = false; if store.problem == nil { Haptic.success() }; dismiss() }
    }
}
