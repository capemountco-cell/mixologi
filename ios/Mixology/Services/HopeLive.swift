import Foundation
import AVFoundation
import Observation

/// A live spoken conversation with Hope. The mic streams to OpenAI's realtime model (through a short-lived
/// key from the Mixology server, so no OpenAI key is on the phone); it hears the bartender, decides when
/// they've finished, and answers in text. Hope then says the answer in her ElevenLabs voice.
/// The mic pauses while Hope talks so she never hears herself.
@MainActor
@Observable
final class HopeLive {
    enum Phase: Equatable { case idle, connecting, listening, hearing, thinking, speaking, failed(String) }
    struct Line: Identifiable, Equatable {
        let id: String
        var fromHope: Bool
        var text: String
    }

    private(set) var phase: Phase = .idle
    private(set) var lines: [Line] = []
    /// Hope's reply as it streams in, before she says it.
    private(set) var drafting = ""
    /// The bartender can stop the mic without ending the conversation.
    var micOn = true { didSet { mic.gateOpen = micOn && !voice.isSpeaking } }
    let voice = CoachVoice()

    private let api = MixologyAPI()
    private var socket: URLSessionWebSocketTask?
    private let mic = MicStreamer()
    private var watcher: Task<Void, Never>?
    private var wasSpeaking = false

    var isActive: Bool {
        switch phase { case .idle, .failed: return false; default: return true }
    }

    /// Connects and starts listening. `context` is the house book (and the drink in focus);
    /// `opening` tells Hope how to begin.
    func start(context: String, opening: String) async {
        guard !isActive else { return }
        phase = .connecting
        lines = []
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .failed("Mixology needs the microphone to hear you. Turn it on in Settings › Mixology.")
            return
        }
        struct Token: Decodable { var key: String; var model: String? }
        let token: Token
        do {
            let name = UserDefaults.standard.string(forKey: SettingsKey.name) ?? ""
            token = try await api.call("realtime_token", ["context": context, "name": name], as: Token.self, timeout: 15)
        } catch {
            phase = .failed("Couldn't reach Hope: \(error.localizedDescription)")
            return
        }
        var req = URLRequest(url: URL(string: "wss://api.openai.com/v1/realtime?model=\(token.model ?? "gpt-realtime")")!)
        req.setValue("Bearer \(token.key)", forHTTPHeaderField: "Authorization")
        let ws = URLSession.shared.webSocketTask(with: req)
        socket = ws
        ws.resume()
        receive(ws)

        Self.configureTalkSession()
        do {
            try mic.start { [weak ws] base64 in
                let msg = #"{"type":"input_audio_buffer.append","audio":""# + base64 + #""}"#
                ws?.send(.string(msg)) { _ in }
            }
        } catch {
            phase = .failed("The microphone didn't start: \(error.localizedDescription)")
            stop()
            return
        }
        mic.gateOpen = false
        // Ask Hope to open the conversation herself.
        send(["type": "conversation.item.create",
              "item": ["type": "message", "role": "user", "content": [["type": "input_text", "text": opening]]]])
        send(["type": "response.create"])
        phase = .thinking
        watch()
    }

    func stop() {
        watcher?.cancel()
        mic.stop()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        voice.stop()
        if case .failed = phase {} else { phase = .idle }
        CoachVoice.configureAudioSession()
    }

    /// Cut Hope off and listen now.
    func interrupt() {
        voice.stop()
        send(["type": "response.cancel"])
        drafting = ""
    }

    // MARK: - Socket

    private func send(_ obj: [String: Any]) {
        guard let ws = socket, let d = try? JSONSerialization.data(withJSONObject: obj), let s = String(data: d, encoding: .utf8) else { return }
        ws.send(.string(s)) { _ in }
    }

    private func receive(_ ws: URLSessionWebSocketTask) {
        Task { [weak self] in
            while true {
                guard let msg = try? await ws.receive() else {
                    await MainActor.run {
                        guard let self, self.socket === ws else { return }
                        self.phase = .failed("The connection to Hope dropped. Tap to talk again.")
                        self.stop()
                    }
                    return
                }
                var data: Data?
                switch msg {
                case let .string(s): data = s.data(using: .utf8)
                case let .data(d): data = d
                @unknown default: break
                }
                guard let data, let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                await MainActor.run { self?.handle(event) }
            }
        }
    }

    private func handle(_ e: [String: Any]) {
        let type = e["type"] as? String ?? ""
        switch type {
        case "input_audio_buffer.speech_started":
            if !voice.isSpeaking { phase = .hearing }
        case "input_audio_buffer.speech_stopped":
            phase = .thinking
            // Hold the bartender's place in the transcript; the words arrive a moment later.
            if let id = e["item_id"] as? String, !lines.contains(where: { $0.id == id }) {
                lines.append(Line(id: id, fromHope: false, text: "…"))
            }
        case "conversation.item.input_audio_transcription.completed":
            let text = (e["transcript"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let id = e["item_id"] as? String ?? UUID().uuidString
            if let i = lines.firstIndex(where: { $0.id == id }) {
                if text.isEmpty { lines.remove(at: i) } else { lines[i].text = text }
            } else if !text.isEmpty {
                lines.append(Line(id: id, fromHope: false, text: text))
            }
        case "response.output_text.delta", "response.text.delta":
            drafting += e["delta"] as? String ?? ""
        case "response.output_text.done", "response.text.done":
            let text = (e["text"] as? String ?? drafting).trimmingCharacters(in: .whitespacesAndNewlines)
            drafting = ""
            guard !text.isEmpty else { return }
            lines.append(Line(id: e["item_id"] as? String ?? UUID().uuidString, fromHope: true, text: text))
            mic.gateOpen = false
            send(["type": "input_audio_buffer.clear"])
            voice.say(text, priority: 3, patient: true)
            if voice.isSpeaking { phase = .speaking } else { phase = .listening; mic.gateOpen = micOn }
        case "error":
            let err = e["error"] as? [String: Any]
            let code = err?["code"] as? String ?? ""
            // Harmless: a turn with nothing in it, or cancelling when nothing was running.
            if ["input_audio_buffer_commit_empty", "response_cancel_not_active"].contains(code) { return }
            phase = .failed(err?["message"] as? String ?? "Hope hit a problem.")
        default:
            break
        }
    }

    /// Re-opens the mic once Hope has finished speaking.
    private func watch() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard let self else { return }
                let speaking = self.voice.isSpeaking
                if self.wasSpeaking && !speaking {
                    self.mic.gateOpen = self.micOn
                    if self.phase == .speaking { self.phase = .listening }
                } else if !speaking && self.phase == .thinking && self.drafting.isEmpty && !self.mic.gateOpen && self.lines.contains(where: \.fromHope) {
                    self.mic.gateOpen = self.micOn
                }
                self.wasSpeaking = speaking
            }
        }
    }

    /// Speaker plus mic with the iPhone's echo cancellation.
    static func configureTalkSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
        try? s.setActive(true)
    }
}

/// Captures the mic and hands over 24 kHz, 16-bit mono PCM chunks as base64, the format the realtime model takes.
final class MicStreamer {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true)!
    /// When closed, audio is dropped (Hope is talking, or the mic is paused).
    var gateOpen = false

    func start(onChunk: @escaping (String) -> Void) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, let conv = AVAudioConverter(from: format, to: target) else {
            throw NSError(domain: "Mic", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone input"])
        }
        converter = conv
        let ratio = target.sampleRate / format.sampleRate
        input.installTap(onBus: 0, bufferSize: 2400, format: format) { [weak self] buffer, _ in
            guard let self, self.gateOpen else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: self.target, frameCapacity: capacity) else { return }
            var fed = false
            var err: NSError?
            conv.convert(to: out, error: &err) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            guard err == nil, out.frameLength > 0, let ch = out.int16ChannelData else { return }
            let data = Data(bytes: ch[0], count: Int(out.frameLength) * 2)
            onChunk(data.base64EncodedString())
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        converter = nil
    }
}
