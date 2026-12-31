#if os(macOS)
import SwiftUI
import AppKit

/// `Companion --film <folder> [--every seconds] [-pace p] [-offline] [-mute]`: the hands-free story as numbered pictures.
/// `Companion --shot <stage> <out.png> [--t seconds] [--clock seconds]`: draws one screen with sample state, then exits.
@MainActor enum Shot {
    static func run() -> Never {
        let args = CommandLine.arguments
        let i = args.firstIndex(of: "--shot")!
        guard args.count > i + 2, let stage = Stage(rawValue: args[i + 1]) else {
            print("usage: --shot <\(Stage.allCases.map(\.rawValue).joined(separator: "|"))> <out.png> [--t seconds]")
            exit(2)
        }
        let out = URL(fileURLWithPath: args[i + 2])
        let t = args.firstIndex(of: "--t").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } ?? 1.5

        let (window, host) = open(Store.sample(stage))
        DispatchQueue.main.asyncAfter(deadline: .now() + t) {
            guard let png = capture(window, host) else { print("could not draw"); exit(1) }
            do { try png.write(to: out); print(out.path); exit(0) } catch { print(error.localizedDescription); exit(1) }
        }
        NSApplication.shared.run()
        exit(0)
    }

    static func film() -> Never {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--film"), args.count > i + 1 else { print("usage: --film <folder> [--every seconds]"); exit(2) }
        let folder = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let every = args.firstIndex(of: "--every").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } ?? 1
        var options = Launch.current
        options.autoplay = true
        let store = Store.launch(options), (window, host) = open(store), started = Date()
        let camera = Task { @MainActor in
            var n = 0, last: Stage?
            while !Task.isCancelled {
                if store.stage != last { last = store.stage; print(String(format: "%.1f s", Date().timeIntervalSince(started)), store.stage.rawValue, store.offline ? "(recording)" : "(live)", store.problem ?? "") }
                if let png = capture(window, host) { try? png.write(to: folder.appending(path: String(format: "%05d.png", n))) }
                n += 1
                let wait = started.addingTimeInterval(Double(n) * every).timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) } else { await Task.yield() }
            }
        }
        Task { @MainActor in
            await Autoplay(store).run()
            try? await Task.sleep(for: .seconds(1.5))
            camera.cancel()
            exit(0)
        }
        NSApplication.shared.run()
        exit(0)
    }

    private static let size = NSSize(width: 402, height: 874)

    /// Off screen, with the same safe areas as a 402 x 874 iPhone, so layouts match the phone.
    private static func open(_ store: Store) -> (NSWindow, NSView) {
        NSApplication.shared.setActivationPolicy(.accessory)
        let args = CommandLine.arguments
        let clock = args.firstIndex(of: "--clock").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil }
        let host = NSHostingView(rootView: RootView().safeAreaPadding(.top, 62).safeAreaPadding(.bottom, 34)
            .environment(store).environment(\.designClock, clock).frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -3000, y: 0), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: store.isNight ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        return (window, host)
    }

    private static func capture(_ window: NSWindow, _ host: NSView) -> Data? {
        // What the window server composited: includes blurs, Canvas and shaders. Our own window, so no permission is needed.
        if !CommandLine.arguments.contains("--cache"),
           let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .bestResolution]),
           image.width >= Int(size.width) * 2 {
            return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
#endif
