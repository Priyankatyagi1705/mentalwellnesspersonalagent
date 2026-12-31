import Foundation

/// Runs the core checks without Xcode. `--live` also walks the whole story against the real Sprite.
/// `--signals` prints the sample life as the server receives it.
@main enum TestMain {
    @MainActor static func main() async {
        setvbuf(stdout, nil, _IONBF, 0)
        if CommandLine.arguments.contains("--signals") {
            print(String(decoding: (try? JSONEncoder.companion.encode(SampleLife(now: SampleLife.thursday()).everything)) ?? Data(), as: UTF8.self))
            exit(0)
        }
        await CoreChecks.all()
        if CommandLine.arguments.contains("--live") {
            if let address = AgentAddress.fromBundle() {
                let agent = LiveAgent(address), started = Date()
                let store = Store(agent: agent, options: Launch(["app"]))
                await CoreChecks.walkThrough(store, live: true)
                print("live story took \(Int(Date().timeIntervalSince(started))) s")
            } else { CoreChecks.check(false, "no Secrets.local.json, so nothing live to test") }
        }
        print(CoreChecks.failures.isEmpty ? "ok, \(CoreChecks.count) checks" : "\(CoreChecks.failures.count) of \(CoreChecks.count) checks failed")
        exit(CoreChecks.failures.isEmpty ? 0 : 1)
    }
}
