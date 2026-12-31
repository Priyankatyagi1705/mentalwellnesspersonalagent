import SwiftUI
import UniformTypeIdentifiers

/// "What can I read?" Every source earns its place, and all of them start off.
@MainActor struct ConnectScreen: View {
    @Environment(Store.self) private var store
    @State private var importing = false
    @State private var busy: SourceKind?
    @State private var lastOn: Date?
    @State private var turningOn = false

    private struct Source { var kind: SourceKind; var name: String; var why: String; var tint: Color }
    private var sources: [Source] { [
        .init(kind: .messages, name: "Messages", why: "Only the chat you import", tint: Ink.sky),
        .init(kind: .health, name: "Sleep", why: "Which nights went badly", tint: Ink.lilac),
        .init(kind: .journal, name: "Journal", why: "What's on your mind", tint: Ink.sun),
        .init(kind: .calendar, name: "Calendar", why: "Evenings that are open", tint: Ink.leaf),
        .init(kind: .notes, name: "Notes", why: "Thoughts you jot down", tint: Ink.sun),
        .init(kind: .music, name: "Music", why: "Songs that suit you", tint: Ink.lilac),
        .init(kind: .location, name: "Location", why: "Good places close by", tint: Ink.leaf),
    ] }

    var body: some View {
        Page {
            SetupBar(step: 1) { store.go(.welcome) }
            HeadRow(text: "What can I read?", support: "Only what you turn on.", mood: lastOn == nil ? .curious : .happy)
            VStack(spacing: 0) {
                everything
                ForEach(Array(sources.enumerated()), id: \.element.kind) { i, s in
                    row(s).reveal(0.05 + Double(i) * 0.05)
                }
                later
                Text("You can delete any of this later.").font(.small).foregroundStyle(Ink.soft)
                    .frame(maxWidth: .infinity).padding(.top, 4).padding(.bottom, 10)
            }
            .background(Ink.card, in: .rect(cornerRadius: 28))
            .padding(.top, 18)
        } footer: {
            ProblemNote(retryTitle: "Okay") {}
            MainAction(title: "Continue", missing: store.connected.isEmpty ? "Turn on at least one" : nil, busy: busy != nil) { store.go(.helps) }
        }
        .animation(.settle, value: store.connected)
        .animation(.settle, value: lastOn)
        .sheet(isPresented: $importing) { ImportChatSheet() }
        .onChange(of: store.connected.count) { old, new in
            guard new > old else { return }
            Haptic.tap(); let now = Date(); lastOn = now
            Task { try? await Task.sleep(for: .seconds(1.4)); if lastOn == now { lastOn = nil } }
        }
    }

    /// One switch for the lot. The chat still has to be picked, so that comes last.
    private var available: [SourceKind] {
        sources.map(\.kind).filter { store.sampleMode || ![.journal, .notes, .music].contains($0) }
    }
    private var allOn: Bool { available.allSatisfy(store.connected.contains) }
    private var everything: some View {
        Button { allOn ? available.forEach(store.turnOff) : turnOnAll() } label: {
            HStack {
                Text(allOn ? "Everything is on" : "Turn on all").font(.lead)
                Spacer(minLength: 6)
                if turningOn { ProgressView().controlSize(.small).frame(width: 52) } else { Knob(on: allOn) }
            }
            .padding(.horizontal, 16).frame(minHeight: 54).background(Ink.sun.opacity(allOn ? 0.75 : 0.4)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(busy != nil || turningOn)
        .clipShape(.rect(topLeadingRadius: 28, topTrailingRadius: 28))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Turn on all sources").accessibilityValue(allOn ? "On" : "Off").accessibilityAddTraits(.isToggle)
        .accessibilityAction { allOn ? available.forEach(store.turnOff) : turnOnAll() }
        .padding(.bottom, 4)
    }
    private func turnOnAll() {
        guard !turningOn else { return }
        turningOn = true
        Task {
            for kind in available where kind != .messages && !store.connected.contains(kind) {
                busy = kind
                await store.connect(kind)
            }
            busy = nil; turningOn = false
            if !store.connected.contains(.messages) { importing = true }
        }
    }

    private func row(_ s: Source) -> some View {
        let on = store.connected.contains(s.kind)
        return Button { toggle(s.kind, on) } label: {
            HStack(spacing: 14) {
                Image(systemName: SourceIcon.name(s.kind == .health ? "sleep" : s.kind.rawValue))
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(Ink.cream)
                    .frame(width: 42, height: 42).background(on ? s.tint : Ink.raised, in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.name).font(.lead)
                    Text(on ? store.received(s.kind) ?? s.why : s.why)
                        .font(.small).foregroundStyle(Ink.soft).contentTransition(.opacity)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                if busy == s.kind { ProgressView().controlSize(.small).frame(width: 52) } else { Knob(on: on) }
            }
            .padding(.vertical, 6).padding(.horizontal, 16).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(busy != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(s.name). \(s.why)")
        .accessibilityValue(on ? "On. \(store.received(s.kind) ?? "")" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction { toggle(s.kind, on) }
    }
    private var later: some View {
        HStack(spacing: 14) {
            Image(systemName: "cross.case").font(.system(size: 18, weight: .semibold)).frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text("Clinical notes").font(.lead)
                Text("Coming later").font(.small)
            }
            Spacer()
        }
        .foregroundStyle(Ink.soft).padding(.vertical, 6).padding(.horizontal, 16).accessibilityElement(children: .combine)
    }
    private func toggle(_ kind: SourceKind, _ on: Bool) {
        if on { Haptic.tap(); store.turnOff(kind); return }
        if kind == .messages { importing = true; return }
        busy = kind
        Task { await store.connect(kind); busy = nil }
    }
}

@MainActor private struct Knob: View {
    var on: Bool
    var body: some View {
        Capsule().fill(on ? Ink.peach : Ink.line).frame(width: 52, height: 32)
            .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).shadow(color: .black.opacity(0.12), radius: 2, y: 1).padding(3) }
    }
}

/// One chat comes in. The others visibly go out of focus.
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
            Text("Import one chat").font(.title).accessibilityAddTraits(.isHeader)
            Text("I'll read this one. I won't see the others.").font(.copy).foregroundStyle(Ink.soft).padding(.top, 6)
            VStack(spacing: 8) {
                ForEach(offered, id: \.self) { chat in
                    let on = picked == chat, hidden = picked != nil && !on
                    Button {
                        Haptic.soft()
                        withAnimation(.settle) { picked = chat }
                    } label: {
                        HStack {
                            Text(chat).font(.lead).blur(radius: hidden ? 6 : 0).opacity(hidden ? 0.5 : 1)
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : hidden ? "eye.slash" : "circle")
                                .font(.system(size: hidden ? 17 : 24, weight: .medium))
                                .foregroundStyle(on ? Ink.peachText : Ink.faint).frame(width: 28)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .padding(.horizontal, 18).frame(minHeight: 56)
                        .background(on ? Ink.sky.opacity(0.45) : Ink.raised.opacity(hidden ? 0.45 : 1), in: .rect(cornerRadius: 18))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(busy)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.top, 18)
            if store.sampleMode {
                MainAction(title: "Import \(picked ?? "")", missing: picked == nil ? "Pick one" : nil, busy: busy) {
                    guard let picked else { return }
                    run { await store.importChat(named: picked) }
                }
                .padding(.top, 20)
                TextAction(title: "Use my own WhatsApp export") { picking = true }.padding(.top, 4)
                Text("The four above are sample chats.")
                    .font(.small).foregroundStyle(Ink.soft).frame(maxWidth: .infinity).padding(.top, 2)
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
