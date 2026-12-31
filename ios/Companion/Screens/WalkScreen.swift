import SwiftUI

/// Phone away, scenery in. The panel leaves before the sky peaks.
@MainActor struct WalkScreen: View {
    @Environment(Store.self) private var store
    @State private var beat: Beat = .pocket
    @State private var base = 0.0
    @State private var since = Date()
    @State private var evening = 0.0
    @State private var words = false
    enum Beat { case pocket, walking, arrived }
    private let length = 25.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: beat != .walking)) { t in
            let k = beat == .walking ? min(1, base + t.date.timeIntervalSince(since) / length) : beat == .arrived ? 1 : 0
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    SkyScene(progress: 0.08 + 0.47 * k + evening * 0.45, pink: pink, walking: beat == .walking).ignoresSafeArea()
                    WalkersScene(walking: beat == .walking, arrived: beat == .arrived, progress: 0.08 + 0.47 * k + evening * 0.45, pink: pink)
                        .frame(height: min(330, geo.size.height * 0.4))
                        .padding(.bottom, geo.size.height * 0.03)
                        .opacity(1 - evening)
                        .accessibilityLabel(beat == .arrived ? "You and Companion watching the sunset" : "You and Companion walking")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .overlay(alignment: .top) { if beat == .walking { panel(k).transition(.opacity.combined(with: .offset(y: -30))) } }
            .onChange(of: k >= 1) { _, there in if there, beat == .walking { arrive() } }
        }
        .overlay { if beat == .pocket { pocket.transition(.opacity) } }
        .overlay(alignment: .top) {
            if beat == .arrived, words, evening == 0 {
                Text("You're here.").font(.hero).foregroundStyle(.white).shadow(color: .black.opacity(0.25), radius: 10)
                    .padding(.top, 60).transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if beat == .arrived, evening == 0 {
                Button { night() } label: {
                    Text("Later that night").font(.lead).foregroundStyle(.white).padding(.horizontal, 22).frame(minHeight: 48)
                        .background(.black.opacity(0.28), in: .capsule)
                }
                .buttonStyle(.plain).padding(.top, 14).reveal(5)
            }
        }
        .task {
            guard beat == .pocket else { return }
            try? await Task.sleep(for: .seconds(3.2))
            begin()
        }
    }

    private var pink: Double { max(0.75, store.plan?.sky?.pinkChance ?? 1) }

    private var pocket: some View {
        VStack(spacing: 18) {
            Creature(mood: .happy).frame(width: 150, height: 150).accessibilityHidden(true)
            Text("Put me in your pocket").font(.hero).multilineTextAlignment(.center)
            Text("Look up. I'll keep track.").font(.lead).foregroundStyle(Ink.soft)
        }
        .foregroundStyle(Ink.cream)
        .padding(Gap.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { DayBackground(time: 1).ignoresSafeArea() }
        .environment(\.colorScheme, .light)
        .contentShape(Rectangle()).onTapGesture(perform: begin)
        .accessibilityAddTraits(.isButton).accessibilityHint("Starts the walk")
    }

    private func panel(_ k: Double) -> some View {
        // Too far to walk to: it is a walk once you are there.
        let place = store.firstPlace, near = (place?.walkMinutes ?? 10) <= 40
        let total = near ? place?.walkMinutes ?? 10 : 25, songs = store.plan?.songs ?? []
        return HStack(spacing: 16) {
            RouteMap(progress: k).frame(width: 96, height: 96).clipShape(.rect(cornerRadius: 20)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(max(1, total - Int(k * Double(total)))) min left").font(.title).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText())
                if let place { Text(near ? "to \(place.name)" : "around \(place.name)").font(.copy).foregroundStyle(Ink.soft) }
                if !songs.isEmpty {
                    Label(songs[min(songs.count - 1, Int(k * Double(songs.count)))], systemImage: "music.note").font(.small).lineLimit(1)
                        .contentTransition(.opacity).padding(.top, 4).accessibilityLabel("Song for this part: \(songs[min(songs.count - 1, Int(k * Double(songs.count)))])")
                }
            }
            Spacer(minLength: 0)
            Button { skip(k) } label: { Image(systemName: "forward.fill").font(.system(size: 17, weight: .semibold)).target() }
                .buttonStyle(.plain).accessibilityLabel("Skip ahead")
        }
        .foregroundStyle(Ink.cream)
        .padding(12)
        .background(Ink.card.opacity(0.94), in: .rect(cornerRadius: 30))
        .environment(\.colorScheme, .light)
        .padding(.horizontal, 16).padding(.top, 6)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func begin() {
        guard beat == .pocket else { return }
        Haptic.soft(); since = Date(); base = 0
        withAnimation(.easeInOut(duration: 1.2)) { beat = .walking }
    }
    private func skip(_ k: Double) {
        Haptic.tap(); base = min(1, k + 0.3); since = Date()
        if base >= 1 { arrive() }
    }
    private func arrive() {
        guard beat == .walking else { return }
        Haptic.success()
        withAnimation(.easeInOut(duration: 1.2)) { beat = .arrived }
        Task {
            try? await Task.sleep(for: .seconds(1)); withAnimation(.easeInOut(duration: 1)) { words = true }
            try? await Task.sleep(for: .seconds(2.6)); withAnimation(.easeInOut(duration: 1.4)) { words = false }
        }
    }
    private func night() {
        withAnimation(.easeInOut(duration: 2)) { evening = 1 }
        Task { try? await Task.sleep(for: .seconds(1.7)); store.go(.checkin) }
    }
}
