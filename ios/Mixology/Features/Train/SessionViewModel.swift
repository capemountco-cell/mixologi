import Foundation
import SwiftUI
import SwiftData
import Observation

/// Drives one live set: camera frames → pose → metrics → reps → coach voice.
@MainActor
@Observable
final class SessionViewModel {
    enum Stage: Equatable { case permission, positioning, countdown(Int), active, finished }

    let spec: ExerciseSpec
    let target: Int
    let heightCm: Double
    let style: CoachStyle
    let aiCoach: Bool
    let userName: String

    let camera = CameraPoseService()
    let voice: CoachVoice
    private let api = MixologyAPI()
    private let engine: RepEngine
    private var coach: CoachEngine
    private var smoother = PoseSmoother()

    private(set) var stage: Stage = .positioning
    private(set) var pose: Pose?
    private(set) var metrics = FrameMetrics()
    private(set) var snapshot = EngineSnapshot()
    private(set) var reps: [RepResult] = []
    private(set) var cue: String = ""
    private(set) var cueIsGood = true
    private(set) var history: [(t: Double, signal: Double, speed: Double)] = []
    private(set) var wristTrail: [CGPoint] = []
    private(set) var startedAt = Date()
    private(set) var elapsed: Double = 0
    private(set) var recap: String = ""
    private(set) var focus: String = ""
    private(set) var milestone: String?
    var mirrored: Bool { camera.isMirrored }

    private var t0: TimeInterval?
    private var lastPoseTime: TimeInterval = 0
    private var visibleSince: TimeInterval?
    private var countdownTask: Task<Void, Never>?
    private var lostSince: TimeInterval?
    private let personalBest: Int
    private var bestAnnounced = false

    init(spec: ExerciseSpec, target: Int, heightCm: Double, style: CoachStyle, aiCoach: Bool, voiceOn: Bool,
         userName: String, personalBest: Int) {
        self.spec = spec
        self.target = target
        self.heightCm = heightCm
        self.style = style
        self.aiCoach = aiCoach
        self.userName = userName
        self.personalBest = personalBest
        engine = RepEngine(spec: spec, heightCm: heightCm)
        coach = CoachEngine(spec: spec, target: target, userName: userName)
        voice = CoachVoice()
        voice.enabled = voiceOn
    }

    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var currentRep: Int { min(target, reps.count + (stage == .active ? 1 : 0)) }
    var scoreNow: Int { reps.last?.score ?? 0 }
    var averageScore: Int { reps.isEmpty ? 0 : reps.map(\.score).reduce(0, +) / reps.count }

    func start() async {
        CoachVoice.configureAudioSession()
        guard await CameraPoseService.requestAccess() else { stage = .permission; return }
        camera.onPose = { [weak self] p in self?.handle(p) }
        camera.configure(position: .front)
        camera.start()
        stage = .positioning
        // Warm the voice cache with this set's counts and cues so they play instantly.
        var phrases = (1...max(1, target)).map { CoachEngine.countWord($0) + "." }
        phrases += spec.checks.map(\.cue)
        phrases += ["Last one!", "Three more.", "Step back so I can see your whole body.", "And that's the set! Nice work.",
                    "Beautiful.", "That's it.", "Great rep.", "Smooth.", "Perfect form.", "Strong.", "Nice and clean.",
                    "Three.", "Two.", "One.", "Go!"]
        voice.prefetch(phrases)
    }

    func stop() {
        countdownTask?.cancel()
        camera.stop()
        camera.onPose = nil
        voice.stop()
    }

    func flipCamera() {
        camera.flip()
        smoother.reset()
        wristTrail.removeAll()
    }

    func toggleVoice() {
        voice.enabled.toggle()
        if !voice.enabled { voice.stop() }
    }

    /// Ends the set early (or after the target) and moves to the summary.
    func finish() {
        guard stage != .finished else { return }
        stage = .finished
        elapsed = Date().timeIntervalSince(startedAt)
        camera.stop()
        let u = coach.setComplete(now: now)
        voice.say(reps.isEmpty ? "No reps this time. Let's go again when you're ready." : u.text, priority: 3)
        cue = reps.isEmpty ? "No reps counted" : "Set complete"
        if aiCoach && !reps.isEmpty { requestAI(event: "set_end") }
    }

    // MARK: - Frames

    private func handle(_ raw: Pose?) {
        let t = now
        guard stage != .finished, stage != .permission else { return }
        guard let raw, raw.fullBodyVisible else {
            pose = raw.map { smoother.smooth($0) }
            visibleSince = nil
            if stage == .active {
                if lostSince == nil { lostSince = t }
                if let l = lostSince, t - l > 1.5, let u = coach.bodyLost(now: t) {
                    voice.say(u.text, priority: u.priority)
                    setCue(u.text, good: false)
                }
            } else if stage == .positioning {
                setCue("Step back until your head and feet are in frame", good: false)
            }
            return
        }
        lostSince = nil
        let p = smoother.smooth(raw)
        pose = p
        metrics = MetricsCalculator.compute(p, heightCm: heightCm, speedJoint: spec.speedJoint)

        switch stage {
        case .positioning:
            setCue("Great, hold still", good: true)
            if visibleSince == nil { visibleSince = t }
            if let v = visibleSince, t - v > 0.8 { beginCountdown() }
        case .countdown:
            break
        case .active:
            process(t)
        default:
            break
        }
    }

    private func beginCountdown() {
        guard stage == .positioning else { return }
        stage = .countdown(3)
        countdownTask = Task { [weak self] in
            guard let self else { return }
            let intro = self.coach.sessionStart(now: self.now)
            self.voice.say(intro.text, priority: 3)
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            for n in [3, 2, 1] {
                guard !Task.isCancelled else { return }
                self.stage = .countdown(n)
                self.voice.say(CoachEngine.countWord(n) + ".", priority: 2)
                try? await Task.sleep(nanoseconds: 900_000_000)
            }
            guard !Task.isCancelled else { return }
            self.voice.say("Go!", priority: 2)
            self.stage = .active
            self.startedAt = Date()
            self.engine.reset()
            self.setCue("Go! \(self.spec.phases[1].capitalized) when ready", good: true)
        }
    }

    private func process(_ t: TimeInterval) {
        if t0 == nil { t0 = t }
        let rel = t - (t0 ?? t)
        elapsed = Date().timeIntervalSince(startedAt)
        let completed = engine.process(metrics, at: t)
        snapshot = engine.snapshot
        if let s = snapshot.signal {
            history.append((rel, s, snapshot.speed))
            history.removeAll { rel - $0.t > 15 }
        }
        if let pose, let w = pose.points[Joint.wrist(pose.dominantSide)], spec.speedJoint == .wrist {
            wristTrail.append(w)
            if wristTrail.count > 24 { wristTrail.removeFirst(wristTrail.count - 24) }
        }
        guard let rep = completed else { return }
        reps = engine.reps
        Haptics.rep(score: rep.score)

        let (say, askAI) = coach.repCompleted(rep, now: t)
        if let fault = rep.worstFault(in: spec) { setCue(fault.cue, good: false) }
        else { setCue(rep.score >= 90 ? "Great rep — \(rep.score)" : "Good rep — \(rep.score)", good: true) }
        if rep.score > personalBest && personalBest > 0 && !bestAnnounced && rep.score >= 80 {
            bestAnnounced = true
            milestone = "New personal best: \(rep.score)"
            voice.say("New personal best!", priority: 2)
        } else if rep.score == 100 {
            milestone = "Perfect rep!"
        }
        if let say { voice.say(say.text, priority: say.priority) }
        if reps.count >= target {
            finish()
            return
        }
        if askAI && aiCoach { requestAI(event: "rep") }
    }

    private func setCue(_ text: String, good: Bool) {
        cue = text
        cueIsGood = good
    }

    func clearMilestone() { milestone = nil }

    // MARK: - AI coach

    private func requestAI(event: String) {
        let ctx = coach.aiContext(event: event, reps: reps, focus: focus)
        let requested = now
        let wantsVoice = voice.enabled
        Task { [weak self] in
            guard let self else { return }
            guard let reply = try? await self.api.coach(context: ctx, style: self.style, voice: wantsVoice),
                  let text = reply.text else {
                if event == "set_end" { self.recap = self.localRecap() }
                return
            }
            if let f = reply.focus { self.focus = f }
            if event == "set_end" { self.recap = text }
            guard self.coach.shouldPlayAI(requestedAt: requested, now: self.now, isSetEnd: event == "set_end") else { return }
            if event != "set_end" { self.setCue(text, good: true) }
            if let audio = reply.audioData { self.voice.play(audio: audio, text: text, priority: event == "set_end" ? 3 : 2) }
            else { self.voice.say(text, priority: 2) }
        }
    }

    func localRecap() -> String {
        guard !reps.isEmpty else { return "" }
        var faults: [String: Int] = [:]
        for r in reps { for c in r.checks where !c.passed { faults[c.label, default: 0] += 1 } }
        let top = faults.max { $0.value < $1.value }
        let best = reps.map(\.score).max() ?? 0
        if let top { return "Average \(averageScore), best rep \(best). Next time, focus on: \(top.key.lowercased())." }
        return "Average \(averageScore), best rep \(best). Clean set, every check passed."
    }

    // MARK: - Saving

    func save(into context: ModelContext) -> WorkoutSession? {
        guard !reps.isEmpty else { return nil }
        var faults: [String: Int] = [:]
        for r in reps { for c in r.checks where !c.passed { faults[c.label, default: 0] += 1 } }
        let s = WorkoutSession(exerciseID: spec.id, startedAt: startedAt, duration: max(elapsed, reps.last.map { $0.duration } ?? 0),
                               repScores: reps.map(\.score), targetReps: target, faultCounts: faults,
                               coachRecap: recap.isEmpty ? localRecap() : recap)
        context.insert(s)
        try? context.save()
        Task { await CloudSync.pushPending(context) }
        return s
    }
}

enum Haptics {
    static func rep(score: Int) {
        #if os(iOS)
        let g = UINotificationFeedbackGenerator()
        g.notificationOccurred(score >= 80 ? .success : .warning)
        #endif
    }
}
