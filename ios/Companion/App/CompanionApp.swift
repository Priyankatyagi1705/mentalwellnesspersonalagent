import SwiftUI

@main enum Main {
    @MainActor static func main() {
        #if os(macOS)
        if CommandLine.arguments.contains("--shot") { Shot.run() }
        if CommandLine.arguments.contains("--film") { Shot.film() }
        #endif
        CompanionApp.main()
    }
}

@MainActor struct CompanionApp: App {
    @State private var store: Store
    @Environment(\.scenePhase) private var phase

    init() {
        let store = Store.launch()
        // Before launch ends, or a tap that started the app is missed.
        NotificationTaps.shared.listen(for: store)
        _store = State(initialValue: store)
    }

    var body: some Scene {
        #if os(macOS)
        Window("Companion", id: "main") {
            root.frame(width: 402, height: 874)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        #else
        WindowGroup { root }
        #endif
    }

    private var root: some View {
        RootView()
            .environment(store)
            #if os(iOS) && DEBUG
            .task { if store.options.touches { try? await Task.sleep(for: .seconds(0.5)); TouchDots.attach() } }
            #endif
            .task {
                guard store.options.moment, store.sampleMode else { return }
                #if os(iOS)
                let stay = UIApplication.shared.beginBackgroundTask()   // so it can arrive with the app closed
                defer { UIApplication.shared.endBackgroundTask(stay) }
                #endif
                try? await Task.sleep(for: .seconds(6))
                let m = SampleLife(now: store.now).moment
                store.arrived(messages: m.messages, pulse: m.pulse)
            }
            .task { if store.options.autoplay { await Autoplay(store).run() } }
            .onChange(of: phase) { _, now in if now == .active { Task { await store.refresh() } } }
    }
}
