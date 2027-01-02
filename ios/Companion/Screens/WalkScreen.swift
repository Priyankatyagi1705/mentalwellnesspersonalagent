import SwiftUI

/// The walk, on one quiet screen: how far, what's playing, when the sun goes down. Then the phone can go away.
@MainActor struct WalkScreen: View {
    @Environment(Store.self) private var store
    @State private var base = 0.0
    @State private var since = Date()
    @State private var arrived = false
    private let length = 25.0      // the demo walk, sped up

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 10, paused: arrived)) { t in
            let k = arrived ? 1 : min(1, base + t.date.timeIntervalSince(since) / length)
            page(k).onChange(of: k >= 1) { _, there in if there { arrive() } }
        }
    }

    private var place: Place? { store.firstPlace }
    private var near: Bool { (place?.walkMinutes ?? 10) <= 40 }
    private var total: Int { near ? place?.walkMinutes ?? 10 : 25 }

    private func page(_ k: Double) -> some View {
        let songs = store.plan?.songs ?? [], song = songs.isEmpty ? nil : songs[min(songs.count - 1, Int(k * Double(songs.count)))]
        return Page(plain: true) {
            TopBar { store.go(.home) }
            Headline(text: arrived ? "You're here" : place.map { near ? "Walking to \($0.name)" : "Walking around \($0.name)" } ?? "Out for a walk",
                     support: arrived ? "Take your time. I'll ask how it was later." : "You can put your phone away.")
            Panel(padding: 0) {
                RouteMap(progress: k).frame(height: 220)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(arrived ? "Arrived" : "\(max(1, total - Int(k * Double(total)))) min left").font(.title.monospacedDigit()).contentTransition(.numericText())
                        Spacer()
                        Text("\(total) min walk").font(.small).foregroundStyle(Ink.soft)
                    }
                    ProgressView(value: k).tint(Ink.peach).accessibilityHidden(true)
                }
                .padding(16)
            }
            .clipShape(.rect(cornerRadius: 16)).padding(.top, 18)
            Panel(padding: 0) {
                if let song { line("music.note", song, "Playing from your music") }
                if let sky = store.plan?.sky {
                    if song != nil { Rectangle().fill(Ink.line.opacity(0.7)).frame(height: 1).padding(.leading, 52) }
                    line("sunset", "Sunset at \(When.time(sky.sunset))", sky.words)
                }
            }
            .padding(.top, 12)
        } footer: {
            if arrived { PrimaryButton(title: "Later that evening") { store.go(.checkin) } }
            else { QuietButton(title: "Demo: skip ahead") { skip(k) } }
        }
        .animation(.settle, value: arrived)
    }
    private func line(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Ink.soft).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.copy.weight(.medium)).contentTransition(.opacity)
                Text(detail).font(.small).foregroundStyle(Ink.soft)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).frame(minHeight: 60).accessibilityElement(children: .combine)
    }
    private func skip(_ k: Double) { Haptic.tap(); base = min(1, k + 0.34); since = Date(); if base >= 1 { arrive() } }
    private func arrive() {
        guard !arrived else { return }
        Haptic.success()
        arrived = true
    }
}
