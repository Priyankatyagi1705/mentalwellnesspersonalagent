import SwiftUI

@MainActor struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space

    var body: some View {
        ZStack {
            Ink.night.ignoresSafeArea()
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id("\(store.stage) \(store.cue?.rawValue ?? "")")
                // The next screen fades in over the last one, which stays put until covered: day to night never passes through gray.
                // Nothing slides, because skies run edge to edge and moving one would show its edge.
                .zIndex(Double(store.visit))
                .transition(.asymmetric(insertion: .opacity.animation(.easeInOut(duration: 0.55)),
                                        removal: .opacity.animation(.linear(duration: 0.05).delay(0.55))))
        }
        .modifier(SendsOwnTexts())
        .environment(\.stageSpace, space)
        .foregroundStyle(Ink.cream)
        .tint(Ink.peach)
        .environment(\.colorScheme, night ? .dark : .light)
        .preferredColorScheme(night ? .dark : .light)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: night)
    }

    /// Daylight by default. The walk, the late check-in and late hours are night.
    private var night: Bool { store.isNight }

    @ViewBuilder private var screen: some View {
        switch store.stage {
        case .welcome: WelcomeScreen()
        case .connect: ConnectScreen()
        case .helps: HelpsScreen()
        case .rules: RulesScreen()
        case .reading: ReadingScreen()
        case .insight: InsightScreen()
        case .home: HomeScreen()
        case .plan: PlanScreen(ending: store.cue == .planSet ? .set : .none)
        case .walk: WalkScreen()
        case .checkin: CheckinScreen()
        case .learned: LearnedScreen(asleep: store.cue == .goodNight)
        case .memory: MemoryScreen()
        case .safety: SafetyScreen()
        }
    }
}

private struct StageSpaceKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }
extension EnvironmentValues {
    /// Shared across screens, so one element can travel from screen to screen with `matchedGeometryEffect`.
    var stageSpace: Namespace.ID? {
        get { self[StageSpaceKey.self] }
        set { self[StageSpaceKey.self] = newValue }
    }
}
