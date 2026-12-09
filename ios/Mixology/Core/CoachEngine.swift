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

struct Utterance: Equatable {
    var text: String
    var priority: Int
    /// For dedupe ("time", "accuracy", ...).
    var key: String
}

/// Decides what Hope says and when. Instant lines (corrections, counts, step calls) are built
/// locally so they play with no wait; adaptive lines are requested from the AI every few attempts
/// and at the end of a session.
struct CoachEngine {
    var userName: String = ""
    var cooldown: TimeInterval = 2.0
    var repeatWindow: TimeInterval = 12
    var aiEvery = 2

    private(set) var lastSpoke: TimeInterval = -.infinity
    private var lastSaid: [String: TimeInterval] = [:]
    private var praiseCounter = 0
    private var faultStreak: [String: Int] = [:]

    init(userName: String = "") { self.userName = userName }

    static let praise = ["Beautiful.", "That's it.", "Clean.", "Bang on.", "Lovely technique.", "Smooth.", "Bartender's bartender."]

    mutating func sessionStart(title: String, firstInstruction: String, now: TimeInterval) -> Utterance {
        lastSpoke = now
        let hi = userName.isEmpty ? "Let's get behind the bar." : "Let's get behind the bar, \(userName)."
        return Utterance(text: "\(hi) \(title). \(firstInstruction)", priority: 3, key: "start")
    }

    mutating func framingLost(now: TimeInterval) -> Utterance? {
        guard now - (lastSaid["frame"] ?? -.infinity) > 10 else { return nil }
        return mark(Utterance(text: "Step back so I can see your shoulders and hands.", priority: 2, key: "frame"), now: now)
    }

    /// Specific correction text, including numbers for pours.
    static func correction(for fault: CheckSpec, in attempt: AttemptResult, spec: TechniqueSpec) -> String {
        if fault.id == "accuracy", let ml = attempt.values[.pourMl] {
            let target = spec.targetMl
            let over = ml > target
            return "\(Fmt.num(ml)) ml, aim for \(Fmt.num(target)). \(over ? "Cut a touch sooner." : "Hold it a beat longer.")"
        }
        if fault.id == "time", let s = attempt.values[.shakeTime] ?? attempt.values[.stirTime] {
            return s < fault.lower ? "Only \(Fmt.num(s)) seconds. \(fault.cue)" : "That ran long, \(Fmt.num(s)) seconds. Ease off sooner."
        }
        return fault.cue
    }

    /// After every measured attempt: what to say right now, and whether to ask the AI for an adaptive line.
    mutating func attemptCompleted(_ a: AttemptResult, spec: TechniqueSpec, isLast: Bool, now: TimeInterval) -> (say: Utterance?, askAI: Bool) {
        let askAI = isLast || a.index % aiEvery == 0
        var text: String
        var key = "score"
        var priority = 1
        if let fault = a.worstFault(in: spec) {
            faultStreak[fault.id, default: 0] += 1
            let recent = now - (lastSaid[fault.id] ?? -.infinity) < repeatWindow
            // Pour accuracy always gets its number; other repeats just get the score.
            if !recent || fault.id == "accuracy" {
                text = Self.correction(for: fault, in: a, spec: spec)
                key = fault.id
                priority = 2
            } else {
                text = "\(a.score)."
            }
        } else {
            faultStreak.removeAll()
            praiseCounter += 1
            let line = Self.praise[(praiseCounter - 1) % Self.praise.count]
            text = a.kind == .pour ? "\(Fmt.num(a.values[.pourMl] ?? 0)) ml. \(line)" : "\(a.score). \(line)"
            key = "praise"
        }
        return (mark(Utterance(text: text, priority: priority, key: key), now: now), askAI)
    }

    func streak(for faultId: String) -> Int { faultStreak[faultId] ?? 0 }

    func shouldPlayAI(requestedAt: TimeInterval, now: TimeInterval, isSessionEnd: Bool) -> Bool {
        isSessionEnd || now - requestedAt < 7
    }

    mutating func noteSpoken(_ key: String, now: TimeInterval) {
        lastSpoke = now
        lastSaid[key] = now
    }

    private mutating func mark(_ u: Utterance, now: TimeInterval) -> Utterance {
        lastSpoke = now
        lastSaid[u.key] = now
        return u
    }

    /// Context sent to the AI coach: only what the app measured.
    func aiContext(event: String, sessionTitle: String, spec: TechniqueSpec?, attempts: [AttemptResult], recipe: Recipe?, focus: String?) -> [String: Any] {
        var ctx: [String: Any] = ["event": event, "session": sessionTitle, "attempts_done": attempts.count,
                                  "recent_scores": attempts.suffix(6).map(\.score)]
        if !userName.isEmpty { ctx["name"] = userName }
        if let recipe {
            ctx["recipe"] = ["name": recipe.name, "steps": recipe.steps.map(\.shortLabel)]
        }
        if let last = attempts.last, let spec = spec ?? TechniqueCatalog.all.first(where: { $0.kind == last.kind }) {
            let checkSpecs = Dictionary(uniqueKeysWithValues: spec.checks.map { ($0.id, $0) })
            ctx["last_attempt"] = [
                "technique": spec.name,
                "score": last.score,
                "measured": Dictionary(uniqueKeysWithValues: last.values.map { ($0.key.rawValue, ($0.value * 10).rounded() / 10) }),
                "failed_checks": last.checks.filter { !$0.passed }.map { r -> [String: Any] in
                    let c = checkSpecs[r.id]
                    return ["check": r.label, "measured": c.map { $0.metric.format(r.value) } ?? Fmt.num(r.value),
                            "target": c?.targetText ?? "", "times_in_a_row": streak(for: r.id)]
                },
                "passed_checks": last.checks.filter(\.passed).map(\.label),
            ] as [String: Any]
            if spec.kind == .pour { ctx["pour_target_ml"] = spec.targetMl }
        }
        if event == "session_end" {
            let scores = attempts.map(\.score)
            ctx["avg_score"] = scores.isEmpty ? 0 : scores.reduce(0, +) / scores.count
            ctx["best_score"] = scores.max() ?? 0
            var faults: [String: Int] = [:]
            for a in attempts { for c in a.checks where !c.passed { faults[c.label, default: 0] += 1 } }
            ctx["fault_counts"] = faults
            let pours = attempts.filter { $0.kind == .pour }.compactMap { $0.values[.pourError] }
            if !pours.isEmpty { ctx["pour_errors_pct"] = pours.map { ($0 * 10).rounded() / 10 } }
        }
        if let focus, !focus.isEmpty { ctx["previous_focus"] = focus }
        return ctx
    }
}

enum SpeechText {
    /// Split into sentences so each common phrase ("Beautiful.", a cue) is cached once and reused.
    static func segments(_ text: String) -> [String] {
        var out: [String] = []
        var cur = ""
        for ch in text {
            cur.append(ch)
            if ".!?".contains(ch) {
                let t = cur.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { out.append(t) }
                cur = ""
            }
        }
        let t = cur.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { out.append(t) }
        return out
    }
}
