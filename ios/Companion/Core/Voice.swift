import Foundation
import AVFoundation

/// Records what the person says and plays what Companion answers. Both report a 0...1 level about 30 times a second.
@MainActor final class Voice: NSObject {
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()
    private var meter: Task<Void, Never>?
    private var finished: CheckedContinuation<Void, Never>?
    private var onInterrupt: (() -> Void)?
    private var word = 0.0
    var muted = false
    private let file = FileManager.default.temporaryDirectory.appending(path: "companion-talk.m4a")

    override init() {
        super.init()
        synth.delegate = self
        #if os(iOS)
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.interrupt() }
        }
        #endif
    }

    // MARK: Listening

    func allowed() async -> Bool {
        #if os(iOS)
        return await AVAudioApplication.requestRecordPermission()
        #else
        // A bare Mac preview has no usage text to show, so it never asks.
        guard Bundle.main.bundleIdentifier != nil else { return false }
        return await AVCaptureDevice.requestAccess(for: .audio)
        #endif
    }

    func record(level: @escaping (Double) -> Void, interrupted: @escaping () -> Void) throws {
        #if os(iOS)
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth])
        try s.setActive(true)
        #endif
        let r = try AVAudioRecorder(url: file, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue])
        r.isMeteringEnabled = true
        guard r.record(forDuration: 90) else { throw AgentFailure.said("The microphone isn't available right now.") }
        recorder = r
        onInterrupt = interrupted
        measure(level) { [weak self] in
            guard let r = self?.recorder else { return nil }
            r.updateMeters()
            return Self.loudness(r.averagePower(forChannel: 0))
        }
    }

    /// The clip, or nil when it was too short to hold a word. The file is removed either way.
    func finishRecording() -> Data? {
        guard let r = recorder else { return nil }
        meter?.cancel()
        // At its time limit the recorder has already stopped and reports 0.
        let length = r.isRecording ? r.currentTime : 90
        r.stop()
        recorder = nil; onInterrupt = nil
        defer { try? FileManager.default.removeItem(at: file) }
        return length < 0.4 ? nil : try? Data(contentsOf: file)
    }

    // MARK: Speaking

    /// Returns when it has finished, or was stopped. Without a clip the phone's own voice reads the text.
    func speak(_ text: String, clip: Data?, level: @escaping (Double) -> Void) async {
        stopPlaying()
        #if os(iOS)
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? s.setActive(true)
        #endif
        await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                guard !Task.isCancelled else { c.resume(); return }
                finished = c
                if let clip, let p = try? AVAudioPlayer(data: clip) {
                    p.delegate = self
                    p.isMeteringEnabled = true
                    p.volume = muted ? 0 : 1
                    player = p
                    measure(level) { [weak self] in
                        guard let p = self?.player else { return nil }
                        p.updateMeters()
                        return Self.loudness(p.averagePower(forChannel: 0))
                    }
                    if !p.play() { end() }
                } else {
                    let u = AVSpeechUtterance(string: text)
                    u.voice = Self.kindVoice
                    u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
                    u.pitchMultiplier = 1.05
                    u.volume = muted ? 0 : 1
                    word = 0
                    // The system voice has no meter, so each word gives the level a small push.
                    measure(level) { [weak self] in
                        guard let self else { return nil }
                        self.word *= 0.86
                        return self.word
                    }
                    synth.speak(u)
                }
            }
        } onCancel: { Task { @MainActor [weak self] in self?.stopPlaying() } }
        level(0)
        #if os(iOS)
        if recorder == nil { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        #endif
    }

    func stopPlaying() {
        guard finished != nil || player != nil else { return }
        player?.stop(); player = nil
        synth.stopSpeaking(at: .immediate)
        end()
    }

    private func end() {
        meter?.cancel()
        player = nil
        finished?.resume(); finished = nil
    }
    private func interrupt() {
        if recorder != nil { let tell = onInterrupt; _ = finishRecording(); tell?() }
        stopPlaying()
    }

    private func measure(_ report: @escaping (Double) -> Void, _ read: @escaping @MainActor () -> Double?) {
        meter?.cancel()
        meter = Task { @MainActor in
            var smooth = 0.0
            while !Task.isCancelled, let value = read() {
                // Quick to rise, slow to fall, like a voice.
                smooth += (value - smooth) * (value > smooth ? 0.55 : 0.18)
                report(smooth)
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }
    /// Decibels to 0...1. Quiet rooms sit near -50.
    nonisolated static func loudness(_ db: Float) -> Double {
        guard db.isFinite else { return 0 }
        return pow(min(1, max(0, (Double(db) + 50) / 44)), 1.4)
    }
    private static var kindVoice: AVSpeechSynthesisVoice? {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" }
        return english.first { $0.quality == .premium } ?? english.first { $0.quality == .enhanced } ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}

extension Voice: AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(p)
        Task { @MainActor in if let now = self.player, ObjectIdentifier(now) == id { self.end() } }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        // A cancelled line reports didCancel, so this is always the current one.
        Task { @MainActor in if self.player == nil { self.end() } }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor in self.word = min(1, 0.55 + Double(range.length) * 0.05) }
    }
}
