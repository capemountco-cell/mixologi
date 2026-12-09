import Foundation
import SwiftUI
import SwiftData
import Observation

/// What a session is: drilling one technique for a number of attempts, or building a drink step by step.
enum SessionPlan: Hashable, Identifiable {
    case technique(TechniqueSpec, attempts: Int)
    case recipe(Recipe)

    var id: String {
        switch self {
        case let .technique(s, n): return "t-\(s.id)-\(n)-\(s.targetMl)"
        case let .recipe(r): return "r-\(r.id)"
        }
    }
    var title: String {
        switch self {
        case let .technique(s, _): return s.name
        case let .recipe(r): return r.name
        }
    }
}

struct SessionSettings {
    var userName = ""
    var heightCm = BarDefaults.heightCm
    var handedness: Handedness = .right
    var flowMlPerSec = BarDefaults.flowMlPerSec
    var style: CoachStyle = .calm
    var aiCoach = true
    var voiceOn = true

    static func load(_ d: UserDefaults = .standard) -> SessionSettings {
        var s = SessionSettings()
        s.userName = d.string(forKey: SettingsKey.name) ?? ""
        let h = d.double(forKey: SettingsKey.heightCm); if h > 0 { s.heightCm = h }
        s.handedness = Handedness(rawValue: d.string(forKey: SettingsKey.handedness) ?? "") ?? .right
        let f = d.double(forKey: SettingsKey.flowMlPerSec); if f > 0 { s.flowMlPerSec = f }
        s.style = CoachStyle(rawValue: d.string(forKey: SettingsKey.style) ?? "") ?? .calm
        s.aiCoach = d.object(forKey: SettingsKey.aiCoach) as? Bool ?? true
        s.voiceOn = d.object(forKey: SettingsKey.voiceOn) as? Bool ?? true
        return s
    }
}

/// Drives one live session: camera frames → body + hand pose → technique analyzer → scores → Hope's voice.
@MainActor
@Observable
final class SessionViewModel {
    enum Stage: Equatable { case permission, positioning, active, finished }

    let plan: SessionPlan
    let settings: SessionSettings
    let camera = CameraPoseService()
    let voice: CoachVoice
    private let api = MixologyAPI()
    private var coach: CoachEngine
    private var smoother = PoseSmoother()
    private var analyzer: TechniqueAnalyzer?
    private let personalBest: Int

    private(set) var stage: Stage = .positioning
    private(set) var pose: Pose?
    private(set) var hand: HandPose?
    private(set) var snapshot = AnalyzerSnapshot()
    private(set) var attempts: [AttemptResult] = []
    /// Specs used for each attempt (recipe steps change targets), same order as attempts.
    private(set) var attemptSpecs: [TechniqueSpec] = []
    private(set) var stepIndex = 0
    private(set) var stepDone: [Bool] = []
    /// Recipe step index → index into attempts.
    private(set) var stepAttempt: [Int: Int] = [:]
    private(set) var cue = ""
    private(set) var cueIsGood = true
    private(set) var history: [(t: Double, v: Double)] = []
    private(set) var trail: [CGPoint] = []
    private(set) var startedAt = Date()
    private(set) var elapsed: Double = 0
    private(set) var recap = ""
    private(set) var focus = ""
    private(set) var milestone: String?

    private var t0: TimeInterval?
    private var visibleSince: TimeInterval?
    private var lostSince: TimeInterval?
    private var cmPerUnit: Double?
    private var bestAnnounced = false
    private var advanceTask: Task<Void, Never>?

    init(plan: SessionPlan, settings: SessionSettings, personalBest: Int = 0) {
        self.plan = plan
        self.settings = settings
        self.personalBest = personalBest
        coach = CoachEngine(userName: settings.userName)
        voice = CoachVoice()
        voice.enabled = settings.voiceOn
        if case let .recipe(r) = plan { stepDone = Array(repeating: false, count: r.steps.count) }
        analyzer = currentSpec.map { AnalyzerFactory.make($0, flowMlPerSec: settings.flowMlPerSec) }
    }

    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: - Plan helpers

    var recipe: Recipe? { if case let .recipe(r) = plan { return r }; return nil }

    var currentStep: RecipeStep? {
        guard let r = recipe, r.steps.indices.contains(stepIndex) else { return nil }
        return r.steps[stepIndex]
    }

    /// Technique being measured right now (nil on a tap-to-confirm recipe step).
    var currentSpec: TechniqueSpec? {
        switch plan {
        case let .technique(s, _): return s
        case .recipe: return currentStep?.technique
        }
    }

    /// Spec for HUD layout: the current one, or the last measured one while on an action step.
    var displaySpec: TechniqueSpec { currentSpec ?? attemptSpecs.last ?? recipe?.steps.compactMap(\.technique).first ?? TechniqueCatalog.pour }

    var targetAttempts: Int {
        switch plan {
        case let .technique(_, n): return n
        case let .recipe(r): return r.steps.count
        }
    }

    var progressText: String {
        switch plan {
        case .technique:
            return "front view, attempt \(min(targetAttempts, attempts.count + 1)) of \(targetAttempts)"
        case let .recipe(r):
            return "\(r.glass.isEmpty ? r.style : r.glass) · step \(min(r.steps.count, stepIndex + 1)) of \(r.steps.count)"
        }
    }

    var headerTitle: String {
        switch plan {
        case let .technique(s, _): return s.kind == .pour ? "\(s.name) \(Fmt.num(s.targetMl)) ml" : s.name
        case let .recipe(r): return r.name
        }
    }

    var scoreNow: Int { attempts.last?.score ?? 0 }
    var averageScore: Int { attempts.isEmpty ? 0 : attempts.map(\.score).reduce(0, +) / attempts.count }
    var workingOnScreenRight: Bool { settings.handedness == .right ? camera.isMirrored : !camera.isMirrored }
    var isActionStep: Bool { stage == .active && currentStep?.kind == .action }
    var recipeComplete: Bool { recipe != nil && !stepDone.isEmpty && stepDone.allSatisfy { $0 } }

    // MARK: - Lifecycle

    func start() async {
        CoachVoice.configureAudioSession()
        guard await CameraPoseService.requestAccess() else { stage = .permission; return }
        camera.onPose = { [weak self] p, hands in self?.handle(p, hands: hands) }
        camera.configure(position: .front)
        camera.start()
        stage = .positioning
        setCue("Stand back until your shoulders and hands are in frame", good: false)
        var phrases = CoachEngine.praise
        phrases += TechniqueCatalog.all.flatMap { $0.checks.map(\.cue) }.filter { !$0.isEmpty }
        phrases += ["Step back so I can see your shoulders and hands.", "New personal best!"]
        if let r = recipe { phrases += r.steps.map(\.instruction) }
        voice.prefetch(phrases)
    }

    func stop() {
        advanceTask?.cancel()
        camera.stop()
        camera.onPose = nil
        voice.stop()
    }

    func flipCamera() {
        camera.flip()
        smoother.reset()
        trail.removeAll()
    }

    func toggleVoice() {
        voice.enabled.toggle()
        if !voice.enabled { voice.stop() }
    }

    /// Ends the session (early or after the last attempt / step) and shows the summary.
    func finish() {
        guard stage != .finished else { return }
        advanceTask?.cancel()
        stage = .finished
        elapsed = Date().timeIntervalSince(startedAt)
        camera.stop()
        if attempts.isEmpty {
            voice.say("Nothing measured this time. Set up again whenever you're ready.", priority: 3)
            cue = "Nothing measured"
            return
        }
        let line = recipe != nil
            ? (recipeComplete ? "And that's your \(recipe!.name). Average \(averageScore)." : "Stopping there. Average \(averageScore).")
            : "That's the round. Average \(averageScore), best \(attempts.map(\.score).max() ?? 0)."
        voice.say(line, priority: 3)
        cue = recipeComplete || recipe == nil ? "Session complete" : "Stopped early"
        if settings.aiCoach { requestAI(event: "session_end") } else { recap = localRecap() }
    }

    // MARK: - Recipe steps

    /// Confirms a tap-to-confirm step (ice, strain, garnish) or skips a measured one.
    func completeStep() {
        guard recipe != nil, stepDone.indices.contains(stepIndex) else { return }
        stepDone[stepIndex] = true
        advance()
    }

    private func advance() {
        guard let r = recipe else { return }
        if let next = (stepIndex + 1..<r.steps.count).first(where: { !stepDone[$0] }) {
            stepIndex = next
            analyzer = currentSpec.map { AnalyzerFactory.make($0, flowMlPerSec: settings.flowMlPerSec) }
            snapshot = AnalyzerSnapshot()
            history.removeAll()
            trail.removeAll()
            camera.tracksHands = currentSpec.map { $0.kind != .shake } ?? false
            let step = r.steps[stepIndex]
            setCue(step.instruction, good: true)
            voice.say(step.instruction, priority: 2)
        } else {
            finish()
        }
    }

    // MARK: - Frames

    private func handle(_ raw: Pose?, hands: [HandPose]) {
        let t = now
        guard stage == .positioning || stage == .active else { return }
        let body = raw.map { smoother.smooth($0) }
        pose = body
        hand = HandPicker.pick(hands, body: raw, workingOnScreenRight: workingOnScreenRight)
        if let c = Scale.cmPerUnit(raw, heightCm: settings.heightCm) {
            cmPerUnit = cmPerUnit.map { $0 * 0.9 + c * 0.1 } ?? c
        }
        let visible = raw?.upperBodyVisible ?? false

        switch stage {
        case .positioning:
            if visible {
                if visibleSince == nil { visibleSince = t }
                setCue("Great, hold there", good: true)
                if let v = visibleSince, t - v > 0.8 { begin() }
            } else {
                visibleSince = nil
                setCue("Stand back until your shoulders and hands are in frame", good: false)
            }
        case .active:
            if !visible && hand == nil {
                if lostSince == nil { lostSince = t }
                if let l = lostSince, t - l > 2, let u = coach.framingLost(now: t) {
                    voice.say(u.text, priority: u.priority)
                    setCue(u.text, good: false)
                }
            } else { lostSince = nil }
            process(t)
        default: break
        }
    }

    private func begin() {
        guard stage == .positioning else { return }
        stage = .active
        startedAt = Date()
        t0 = now
        camera.tracksHands = currentSpec.map { $0.kind != .shake } ?? false
        let first = currentStep?.instruction ?? currentSpec.map(techniqueIntro) ?? ""
        let u = coach.sessionStart(title: headerTitle, firstInstruction: first, now: now)
        voice.say(u.text, priority: 3)
        setCue(first, good: true)
    }

    private func techniqueIntro(_ s: TechniqueSpec) -> String {
        switch s.kind {
        case .pour: return "Free pour \(Fmt.num(s.targetMl)) ml when you're ready. I'll measure every pour."
        case .shake: return "Lock the tin together and shake when you're ready."
        case .stir: return "Ice in the mixing glass, then start stirring when you're ready."
        }
    }

    private func process(_ t: TimeInterval) {
        elapsed = Date().timeIntervalSince(startedAt)
        guard let analyzer, let spec = currentSpec else { return }
        let frame = Frame(t: t, body: pose, hand: hand, cmPerUnit: cmPerUnit ?? settings.heightCm * Scale.shoulderShareOfHeight / 0.2,
                          workingOnScreenRight: workingOnScreenRight)
        let done = analyzer.process(frame)
        snapshot = analyzer.snapshot
        let rel = t - (t0 ?? t)
        if let v = snapshot.chartValue {
            history.append((rel, v))
            history.removeAll { rel - $0.t > 12 }
        }
        if let p = snapshot.trackedPoint {
            trail.append(p)
            if trail.count > 28 { trail.removeFirst(trail.count - 28) }
        }
        guard var attempt = done else { return }
        attempt.index = attempts.count + 1
        attempts.append(attempt)
        attemptSpecs.append(spec)
        Haptics.attempt(score: attempt.score)

        let isLast: Bool = {
            switch plan {
            case .technique: return attempts.count >= targetAttempts
            case let .recipe(r): return !(stepIndex + 1..<r.steps.count).contains { !stepDone[$0] }
            }
        }()
        let (say, askAI) = coach.attemptCompleted(attempt, spec: spec, isLast: isLast, now: t)
        if let fault = attempt.worstFault(in: spec) {
            setCue(CoachEngine.correction(for: fault, in: attempt, spec: spec), good: false)
        } else {
            setCue(attempt.kind == .pour ? "\(Fmt.num(attempt.values[.pourMl] ?? 0)) ml, on the money" : "Clean, \(attempt.score)", good: true)
        }
        if attempt.score > personalBest && personalBest > 0 && !bestAnnounced && attempt.score >= 80 {
            bestAnnounced = true
            milestone = "New personal best: \(attempt.score)"
            voice.say("New personal best!", priority: 2)
        } else if attempt.score >= 95 {
            milestone = attempt.kind == .pour ? "Bullseye pour!" : "Perfect \(spec.name.lowercased())!"
        }
        if let say { voice.say(say.text, priority: say.priority) }

        switch plan {
        case .technique:
            if isLast { finish(); return }
            if askAI && settings.aiCoach { requestAI(event: "attempt") }
        case .recipe:
            stepAttempt[stepIndex] = attempts.count - 1
            stepDone[stepIndex] = true
            advanceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                guard !Task.isCancelled else { return }
                self?.advance()
            }
        }
    }

    private func setCue(_ text: String, good: Bool) {
        cue = text
        cueIsGood = good
    }

    func clearMilestone() { milestone = nil }

    // MARK: - AI coach

    private func requestAI(event: String) {
        let ctx = coach.aiContext(event: event, sessionTitle: headerTitle, spec: attemptSpecs.last, attempts: attempts,
                                  recipe: recipe, focus: focus)
        let requested = now
        let wantsVoice = voice.enabled
        let isEnd = event == "session_end"
        Task { [weak self] in
            guard let self else { return }
            guard let reply = try? await self.api.coach(context: ctx, style: self.settings.style, voice: wantsVoice),
                  let text = reply.text, !text.isEmpty else {
                if isEnd { self.recap = self.localRecap() }
                return
            }
            if let f = reply.focus { self.focus = f }
            if isEnd { self.recap = text }
            guard self.coach.shouldPlayAI(requestedAt: requested, now: self.now, isSessionEnd: isEnd) else { return }
            if !isEnd { self.setCue(text, good: true) }
            if let audio = reply.audioData { self.voice.play(audio: audio, text: text, words: reply.words, priority: isEnd ? 3 : 2) }
            else { self.voice.say(text, priority: 2) }
        }
    }

    var faultCounts: [String: Int] {
        var f: [String: Int] = [:]
        for a in attempts { for c in a.checks where !c.passed { f[c.label, default: 0] += 1 } }
        return f
    }

    func localRecap() -> String {
        guard !attempts.isEmpty else { return "" }
        let best = attempts.map(\.score).max() ?? 0
        var parts = ["Average \(averageScore), best \(best)."]
        let pours = attempts.compactMap { $0.values[.pourError] }
        if !pours.isEmpty {
            let mean = pours.map(abs).reduce(0, +) / Double(pours.count)
            parts.append("Pours were off by \(Fmt.num(mean))% on average.")
        }
        if let top = faultCounts.max(by: { $0.value < $1.value }) {
            parts.append("Next time, focus on: \(top.key.lowercased()).")
        } else {
            parts.append("Every check passed. Lovely work.")
        }
        return parts.joined(separator: " ")
    }

    // MARK: - Saving

    var snapshotForSave: SessionSnapshot {
        let mode: SessionMode = recipe == nil ? .technique : .recipe
        let ref: String = {
            switch plan {
            case let .technique(s, _): return s.id
            case let .recipe(r): return r.id
            }
        }()
        return SessionSnapshot(id: UUID(), mode: mode, refID: ref, title: headerTitle, startedAt: startedAt,
                               duration: max(elapsed, 1), attempts: attempts.map(AttemptRecord.init),
                               targetAttempts: recipe?.measuredSteps ?? targetAttempts,
                               completed: recipe == nil ? attempts.count >= targetAttempts : recipeComplete,
                               faultCounts: faultCounts)
    }

    func save(into context: ModelContext) -> BarSession? {
        guard !attempts.isEmpty else { return nil }
        let s = snapshotForSave
        let row = BarSession(id: s.id, mode: s.mode, refID: s.refID, title: s.title, startedAt: s.startedAt, duration: s.duration,
                             attempts: s.attempts, targetAttempts: s.targetAttempts, completed: s.completed,
                             faultCounts: s.faultCounts, coachRecap: recap.isEmpty ? localRecap() : recap)
        context.insert(row)
        try? context.save()
        Task { await CloudSync.pushPending(context) }
        return row
    }
}

enum Haptics {
    static func attempt(score: Int) {
        let g = UINotificationFeedbackGenerator()
        g.notificationOccurred(score >= 80 ? .success : .warning)
    }
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
}
