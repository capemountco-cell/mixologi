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
    /// How many words of `caption` Hope has said so far, for word-by-word captions.
    private(set) var spokenWords = 0

    private let api: MixologyAPI
    private var player: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()
    private var queue: [(clips: [Clip], priority: Int, queuedAt: Date, text: String, patient: Bool)] = []
    private var current: [Clip] = []
    private var currentPriority = 0
    private var currentPatient = false
    /// Words of the line already finished by earlier clips.
    private var wordOffset = 0
    private var ticker: Task<Void, Never>?
    private var inflight: [String: Task<Data?, Never>] = [:]
    private let cacheDir: URL

    enum Clip { case phrase(String), audio(Data, text: String, starts: [Double]?) }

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

    /// `patient`: wait for Hope's real voice (live conversation) instead of switching to the on-device voice after 1.6 s.
    func say(_ text: String, priority: Int = 1, patient: Bool = false) {
        enqueue(clips: SpeechText.segments(text).map { .phrase($0) }, priority: priority, text: text, patient: patient)
    }

    func play(audio: Data, text: String, words: [MixologyAPI.WordTime]? = nil, priority: Int = 2) {
        enqueue(clips: [.audio(audio, text: text, starts: words?.map(\.s))], priority: priority, text: text, patient: false)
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
        ticker?.cancel()
        player?.stop()
        synth.stopSpeaking(at: .immediate)
        isSpeaking = false
        caption = ""
        spokenWords = 0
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

    private func enqueue(clips: [Clip], priority: Int, text: String, patient: Bool) {
        guard enabled, !clips.isEmpty else { return }
        // Keep at most one waiting line; a more important one replaces it.
        queue.removeAll { $0.priority <= priority }
        if queue.isEmpty { queue.append((clips, priority, Date(), text, patient)) }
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
        ticker?.cancel()
        if current.isEmpty {
            // The line just finished: show it fully said.
            if isSpeaking { spokenWords = CaptionTiming.words(caption).count }
            // Drop lines that went stale while waiting (except the important ones).
            queue.removeAll { $0.priority < 3 && Date().timeIntervalSince($0.queuedAt) > 4 }
            guard !queue.isEmpty else { isSpeaking = false; return }
            let next = queue.removeFirst()
            current = next.clips
            currentPriority = next.priority
            currentPatient = next.patient
            caption = next.text
            wordOffset = 0
            spokenWords = 0
        } else {
            wordOffset = spokenWordsTarget
            spokenWords = wordOffset
        }
        isSpeaking = true
        let clip = current.removeFirst()
        switch clip {
        case let .audio(d, text, starts): playData(d, text: text, starts: starts, fallback: false)
        case let .phrase(p):
            if let d = cached(p) { playData(d, text: p, starts: cachedStarts(p), fallback: true); return }
            let wait = currentPatient ? 8.0 : 1.6
            Task {
                // Wait briefly for the network; past that, the on-device voice keeps the coaching on time.
                let d = await withTimeout(seconds: wait) { await self.fetchTask(p).value }
                if let d { self.playData(d, text: p, starts: self.cachedStarts(p), fallback: true) } else { self.speakLocally(p) }
            }
        }
    }

    /// Where the word count lands once the clip now playing has finished.
    private var spokenWordsTarget: Int { min(CaptionTiming.words(caption).count, max(spokenWords, wordOffset)) }

    private func playData(_ data: Data, text: String, starts: [Double]?, fallback: Bool) {
        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.volume = isMuted ? 0 : 1
            player = p
            if !isPaused { p.play() }
            usingFallbackVoice = false
            trackWords(player: p, text: text, starts: starts)
        } catch {
            if fallback { speakLocally(text) } else { advance() }
        }
    }

    /// Moves the caption highlight along with the audio, about 30 times a second.
    private func trackWords(player p: AVAudioPlayer, text: String, starts: [Double]?) {
        ticker?.cancel()
        let words = CaptionTiming.words(text)
        let times = (starts?.count == words.count ? starts : nil) ?? CaptionTiming.estimatedStarts(words, duration: p.duration)
        let base = wordOffset
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.player === p else { return }
                self.spokenWords = base + CaptionTiming.spoken(at: p.currentTime, starts: times)
                try? await Task.sleep(nanoseconds: 33_000_000)
            }
        }
        // Advance past this clip's words even if the ticker never caught the last one.
        wordOffset = base + words.count
    }

    private func speakLocally(_ text: String) {
        usingFallbackVoice = true
        ticker?.cancel()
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

    private func cachedStarts(_ text: String) -> [Double]? {
        guard let d = try? Data(contentsOf: cacheDir.appendingPathComponent(key(text) + ".words.json")) else { return nil }
        return try? JSONDecoder().decode([Double].self, from: d)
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
        if let w = reply.words, let j = try? JSONEncoder().encode(w.map(\.s)) {
            try? j.write(to: cacheDir.appendingPathComponent(key(text) + ".words.json"))
        }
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

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange,
                                       utterance: AVSpeechUtterance) {
        let n = CaptionTiming.wordIndex(atCharacter: range.location, in: utterance.speechString) + 1
        Task { @MainActor in self.spokenWords = self.wordOffset + n }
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
