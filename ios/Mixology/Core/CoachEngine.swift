import Foundation

enum CoachStyle: String, CaseIterable, Codable, Identifiable {
    case calm, hype, technical
    var id: String { rawValue }
    var title: String {
        switch self {
        case .calm: return "Calm"
        case .hype: return "Hype"
        case .technical: return "Technical"
        }
    }
}

/// Something the coach wants to say.
struct Utterance: Equatable {
    enum Source: Equatable { case local, ai(event: String) }
    var text: String
    var priority: Int
    var source: Source
    /// For dedupe ("depth", "count", ...).
    var key: String
}

/// Decides what Hope says and when, so cues never pile up or repeat.
/// Corrections and rep counts are generated locally for instant playback;
/// richer, adaptive lines are requested from the AI every few reps and at the end of a set.
struct CoachEngine {
    var spec: ExerciseSpec
    var target: Int
    var userName: String = ""
    /// Minimum gap between utterances (seconds).
    var cooldown: TimeInterval = 2.0
    /// Don't repeat the same correction within this window.
    var repeatWindow: TimeInterval = 9
    /// Ask the AI for an adaptive line every N reps.
    var aiEvery = 3

    private(set) var lastSpoke: TimeInterval = -.infinity
    private var lastSaidKey: [String: TimeInterval] = [:]
    private var praiseCounter = 0
    private var faultStreak: [String: Int] = [:]

    init(spec: ExerciseSpec, target: Int, userName: String = "") {
        self.spec = spec
        self.target = target
        self.userName = userName
    }

    static let numberWords = ["zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten",
                              "Eleven", "Twelve", "Thirteen", "Fourteen", "Fifteen", "Sixteen", "Seventeen", "Eighteen",
                              "Nineteen", "Twenty"]

    static func countWord(_ n: Int) -> String { n < numberWords.count && n > 0 ? numberWords[n] : "\(n)" }

    private static let praise = ["Beautiful.", "That's it.", "Great rep.", "Smooth.", "Perfect form.", "Strong.", "Nice and clean."]

    mutating func sessionStart(now: TimeInterval) -> Utterance {
        lastSpoke = now
        let hi = userName.isEmpty ? "Let's go." : "Let's go, \(userName)."
        return Utterance(text: "\(hi) \(target) \(spec.name.lowercased())s. I'm watching your form, start when you're ready.",
                         priority: 3, source: .local, key: "start")
    }

    mutating func bodyLost(now: TimeInterval) -> Utterance? {
        guard now - (lastSaidKey["frame"] ?? -.infinity) > 8 else { return nil }
        return mark(Utterance(text: "Step back so I can see your whole body.", priority: 2, source: .local, key: "frame"), now: now)
    }

    /// Called after every completed rep. Returns what to say right away and, separately,
    /// whether an AI line should be requested now.
    mutating func repCompleted(_ rep: RepResult, now: TimeInterval) -> (say: Utterance?, askAI: Bool) {
        let n = rep.index
        let count = CoachEngine.countWord(n)
        let remaining = target - n
        if n >= target {
            return (nil, true) // set end handled by setComplete
        }
        var text = count + "."
        var key = "count"
        var priority = 1
        if let fault = rep.worstFault(in: spec) {
            faultStreak[fault.id, default: 0] += 1
            let recent = now - (lastSaidKey[fault.id] ?? -.infinity) < repeatWindow
            if !recent {
                text = "\(count). \(fault.cue)"
                key = fault.id
                priority = 2
            }
        } else {
            faultStreak.removeAll()
            if rep.score >= 90 {
                praiseCounter += 1
                if praiseCounter % 2 == 1 {
                    text = "\(count). \(CoachEngine.praise[(praiseCounter / 2) % CoachEngine.praise.count])"
                    key = "praise"
                }
            }
        }
        if remaining == 1 { text += " Last one!" } else if remaining == 3 && priority == 1 { text += " Three more." }
        let askAI = n % aiEvery == 0
        let u = Utterance(text: text, priority: priority, source: .local, key: key)
        // Counting is always allowed; corrections respect the cooldown.
        if priority > 1 && now - lastSpoke < cooldown { return (Utterance(text: count + ".", priority: 1, source: .local, key: "count"), askAI) }
        return (mark(u, now: now), askAI)
    }

    /// How many reps in a row a fault has shown up (used to tell the AI it's persistent).
    func streak(for faultId: String) -> Int { faultStreak[faultId] ?? 0 }

    mutating func setComplete(now: TimeInterval) -> Utterance {
        mark(Utterance(text: "And that's the set! Nice work.", priority: 3, source: .local, key: "end"), now: now)
    }

    /// Whether an AI line that arrives now is still timely.
    func shouldPlayAI(requestedAt: TimeInterval, now: TimeInterval, isSetEnd: Bool) -> Bool {
        isSetEnd || now - requestedAt < 6
    }

    mutating func noteSpoken(_ key: String, now: TimeInterval) {
        lastSpoke = now
        lastSaidKey[key] = now
    }

    private mutating func mark(_ u: Utterance, now: TimeInterval) -> Utterance {
        lastSpoke = now
        lastSaidKey[u.key] = now
        return u
    }

    /// Context sent to the AI coach. Only numbers the app measured.
    func aiContext(event: String, reps: [RepResult], focus: String?) -> [String: Any] {
        var ctx: [String: Any] = [
            "event": event,
            "exercise": spec.name,
            "target_reps": target,
            "reps_done": reps.count,
            "recent_scores": reps.suffix(6).map { $0.score },
        ]
        if !userName.isEmpty { ctx["name"] = userName }
        if let last = reps.last {
            ctx["last_rep"] = [
                "score": last.score,
                "duration_s": (last.duration * 10).rounded() / 10,
                "peak_speed_mps": (last.peakSpeed * 100).rounded() / 100,
                "failed_checks": last.checks.filter { !$0.passed }.map { r -> [String: Any] in
                    let c = spec.checks.first { $0.id == r.id }
                    return ["check": r.label, "measured": c.map { $0.metric.format(r.value) } ?? Fmt.num(r.value),
                            "target": c?.targetText ?? "", "reps_in_a_row": streak(for: r.id)]
                },
                "passed_checks": last.checks.filter { $0.passed }.map { $0.label },
            ]
        }
        if let first = reps.first, let last = reps.last, reps.count > 1, first.peakSpeed > 0.05 {
            ctx["speed_change_vs_rep1_pct"] = Int(((last.peakSpeed - first.peakSpeed) / first.peakSpeed * 100).rounded())
        }
        if event == "set_end" {
            let scores = reps.map { $0.score }
            ctx["avg_score"] = scores.isEmpty ? 0 : scores.reduce(0, +) / scores.count
            ctx["best_score"] = scores.max() ?? 0
            var faults: [String: Int] = [:]
            for r in reps { for c in r.checks where !c.passed { faults[c.label, default: 0] += 1 } }
            ctx["fault_counts"] = faults
        }
        if let focus, !focus.isEmpty { ctx["previous_focus"] = focus }
        return ctx
    }
}
