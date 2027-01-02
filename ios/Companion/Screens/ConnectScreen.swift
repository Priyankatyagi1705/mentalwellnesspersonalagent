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
        .init(kind: .messages, name: "Messages", why: "To see when you reach out late", job: "Finds late-night texts"),
        .init(kind: .health, name: "Sleep and heart", why: "To see when your body is having a hard time", job: "Finds short nights and a racing heart"),
        .init(kind: .journal, name: "Journal", why: "To hear how it felt, in your words", job: "Finds heavy days, in your words"),
        .init(kind: .calendar, name: "Calendar", why: "To see what filled your evenings", job: "Finds evenings that went quiet"),
        .init(kind: .notes, name: "Notes", why: "To know what's on your mind", job: "Adds what was on your mind"),
        .init(kind: .music, name: "Music", why: "To pick songs that feel like you", job: "Picks songs you already love"),
        .init(kind: .location, name: "Location", why: "To find somewhere good to go", job: "Finds a good place to walk"),
    ]
    private var count: Int { sources.filter { store.connected.contains($0.kind) }.count }

    var body: some View {
        Page(plain: true) {
            SetupBar(step: 1) { store.go(.welcome) }
            Headline(text: "Connect your apps").padding(.top, 8)
            Text("So you don't have to explain everything from the start. Companion reads only what you turn on.")
                .font(.copy).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            HStack {
                Text(count == 0 ? "\(sources.count) connectors" : "\(count) of \(sources.count) connectors on")
                    .font(.small).foregroundStyle(Ink.soft).contentTransition(.numericText())
                Spacer()
                Button(allOn ? "Turn all off" : "Turn all on") { allOn ? available.forEach(store.turnOff) : turnOnAll() }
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
            if count == 0 { Text("Turn on at least one to continue.").font(.small).foregroundStyle(Ink.soft) }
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

    /// "Turn all on". Chats still have to be picked, so that comes last.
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
                        if on, !busy, let got = store.received(s.kind) { Text(s.kind == .messages ? chatCount : got).lineLimit(1).font(.small).foregroundStyle(Ink.soft).transition(.opacity) }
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
    private var chatCount: String {
        let n = store.signals.messages.count
        return store.chats.count == 1 ? "\(n) with \(store.chats[0])" : "\(n) from \(store.chats.count) chats"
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

/// As many chats as they like, and only those.
@MainActor struct ImportChatSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String>
    @State private var busy = false
    @State private var picking = false
    private let chats = ["Sam", "Maya", "Mom", "Friends group"]
    init(picked: Set<String> = []) { _picked = State(initialValue: picked) }
    private var offered: [String] { store.sampleMode ? chats : [] }

    var body: some View {
        SheetBody {
            Text("Choose your chats").font(.title).accessibilityAddTraits(.isHeader)
            Text("Pick as many as you like. Companion reads only these.").font(.copy).foregroundStyle(Ink.soft).padding(.top, 6)
            VStack(spacing: 0) {
                ForEach(offered, id: \.self) { chat in
                    let on = picked.contains(chat)
                    Button { Haptic.tap(); withAnimation(.easeOut(duration: 0.15)) { if picked.remove(chat) == nil { picked.insert(chat) } } } label: {
                        HStack {
                            Text(chat).font(.copy.weight(on ? .semibold : .regular))
                            Spacer()
                            CheckBox(on: on)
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
                PrimaryButton(title: picked.count > 1 ? "Connect \(picked.count) chats" : "Connect chat", busy: busy) {
                    let names = chats.filter(picked.contains)
                    run { await store.importChats(names) }
                }
                .disabled(picked.isEmpty)
                .padding(.top, 20)
                Text("These are sample chats.")
                    .font(.small).foregroundStyle(Ink.soft).frame(maxWidth: .infinity).padding(.top, 12)
            } else {
                Text("In WhatsApp, open each chat, tap its name, then Export chat.").font(.lead).fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Choose the files", busy: busy) { picking = true }.padding(.top, 20)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText, .text, .zip], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, !urls.isEmpty { run { await store.importChatFiles(urls) } }
        }
    }
    private func run(_ work: @escaping () async -> Void) {
        busy = true
        Task { await work(); busy = false; if store.problem == nil { Haptic.success() }; dismiss() }
    }
}
