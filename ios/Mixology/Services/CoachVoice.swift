import Foundation
import AVFoundation
import CryptoKit
import Observation

/// Hope's voice. Plays ElevenLabs audio from the server, caches every phrase on disk so repeated
/// cues play instantly, and falls back to the on-device voice if the network is slow or down.
@MainActor
@Observable
final class CoachVoice: NSObject {
    var enabled = true
    private(set) var caption: String = ""
    private(set) var isSpeaking = false
    private(set) var usingFallbackVoice = false
    /// Paused mid-line: audio holds its place and resumes from there.
    private(set) var isPaused = false
    /// Muted: lines still run (captions keep moving) but make no sound.
    private(set) var isMuted = false

    private let api: MixologyAPI
    private var player: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()
    private var queue: [(clips: [Clip], priority: Int, queuedAt: Date, text: String)] = []
    private var current: [Clip] = []
    private var currentPriority = 0
    private var inflight: [String: Task<Data?, Never>] = [:]
    private let cacheDir: URL

    enum Clip { case phrase(String), audio(Data) }

    init(api: MixologyAPI = MixologyAPI()) {
        self.api = api
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cacheDir = base.appendingPathComponent("hope-voice", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        super.init()
        synth.delegate = self
    }

    static func configureAudioSession() {
        let s = AVAudioSession.sharedInstance()
        // Duck (not stop) the user's music while Hope talks.
        try? s.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .mixWithOthers])
        try? s.setActive(true)
    }

    func say(_ text: String, priority: Int = 1) {
        enqueue(clips: SpeechText.segments(text).map { .phrase($0) }, priority: priority, text: text)
    }

    func play(audio: Data, text: String, priority: Int = 2) {
        enqueue(clips: [.audio(audio)], priority: priority, text: text)
    }

    func pause() {
        guard !isPaused else { return }
        isPaused = true
        player?.pause()
        synth.pauseSpeaking(at: .word)
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        if synth.isPaused { synth.continueSpeaking() }
        else if let player, isSpeaking, !player.isPlaying { player.play() }
    }

    func setMuted(_ m: Bool) {
        isMuted = m
        player?.volume = m ? 0 : 1
        // The on-device voice can't change volume mid-line, so a muted line just ends.
        if m, synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
            advance()
        }
    }

    /// Say the line again from the start, now.
    func replay(_ text: String) {
        isPaused = false
        say(text, priority: 3)
    }

    func stop() {
        isPaused = false
        queue.removeAll()
        current.removeAll()
        player?.stop()
        synth.stopSpeaking(at: .immediate)
        isSpeaking = false
        caption = ""
    }

    /// Warm the cache with phrases a set will need, so the first reps already sound instant.
    func prefetch(_ phrases: [String]) {
        let todo = phrases.flatMap(SpeechText.segments).filter { cached($0) == nil }
        Task {
            for chunk in stride(from: 0, to: todo.count, by: 3) {
                await withTaskGroup(of: Void.self) { g in
                    for p in todo[chunk..<min(chunk + 3, todo.count)] { g.addTask { _ = await self.fetch(p) } }
                }
            }
        }
    }

    // MARK: - Queue

    private func enqueue(clips: [Clip], priority: Int, text: String) {
        guard enabled, !clips.isEmpty else { return }
        // Keep at most one waiting line; a more important one replaces it.
        queue.removeAll { $0.priority <= priority }
        if queue.isEmpty { queue.append((clips, priority, Date(), text)) }
        // Start fetching now so it's ready by the time it plays.
        for case let .phrase(p) in clips where cached(p) == nil { _ = fetchTask(p) }
        if !isSpeaking { advance() }
        else if priority >= 3 && currentPriority < 3 { interrupt() }
    }

    private func interrupt() {
        player?.stop()
        synth.stopSpeaking(at: .immediate)
        current.removeAll()
        advance()
    }

    private func advance() {
        if current.isEmpty {
            // Drop lines that went stale while waiting (except the important ones).
            queue.removeAll { $0.priority < 3 && Date().timeIntervalSince($0.queuedAt) > 4 }
            guard !queue.isEmpty else { isSpeaking = false; return }
            let next = queue.removeFirst()
            current = next.clips
            currentPriority = next.priority
            caption = next.text
        }
        isSpeaking = true
        let clip = current.removeFirst()
        switch clip {
        case let .audio(d): playData(d, fallbackText: nil)
        case let .phrase(p):
            if let d = cached(p) { playData(d, fallbackText: p); return }
            Task {
                // Wait briefly for the network; past that, the on-device voice keeps the coaching on time.
                let d = await withTimeout(seconds: 1.6) { await self.fetchTask(p).value }
                if let d { self.playData(d, fallbackText: p) } else { self.speakLocally(p) }
            }
        }
    }

    private func playData(_ data: Data, fallbackText: String?) {
        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.volume = isMuted ? 0 : 1
            player = p
            if !isPaused { p.play() }
            usingFallbackVoice = false
        } catch {
            if let t = fallbackText { speakLocally(t) } else { advance() }
        }
    }

    private func speakLocally(_ text: String) {
        usingFallbackVoice = true
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "en-US")
        u.rate = 0.52
        if isMuted { advance(); return }
        synth.speak(u)
        if isPaused { synth.pauseSpeaking(at: .immediate) }
    }

    // MARK: - Cache + network

    private func key(_ text: String) -> String {
        let d = SHA256.hash(data: Data(text.lowercased().utf8))
        return d.map { String(format: "%02x", $0) }.joined()
    }

    private func cached(_ text: String) -> Data? {
        try? Data(contentsOf: cacheDir.appendingPathComponent(key(text) + ".mp3"))
    }

    private func fetchTask(_ text: String) -> Task<Data?, Never> {
        if let t = inflight[text] { return t }
        let t = Task { await self.fetch(text) }
        inflight[text] = t
        return t
    }

    private func fetch(_ text: String) async -> Data? {
        if let d = cached(text) { return d }
        guard let reply = try? await api.speak(text), let d = reply.audioData else { return nil }
        try? d.write(to: cacheDir.appendingPathComponent(key(text) + ".mp3"))
        inflight[text] = nil
        return d
    }
}

extension CoachVoice: AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.advance() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.advance() }
    }
}

/// Runs `op`, returning nil if it takes longer than `seconds`.
func withTimeout<T: Sendable>(seconds: Double, _ op: @escaping @Sendable () async -> T?) async -> T? {
    await withTaskGroup(of: T?.self) { g in
        g.addTask { await op() }
        g.addTask { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)); return nil }
        let first = await g.next() ?? nil
        g.cancelAll()
        return first
    }
}
