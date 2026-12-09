import Foundation

/// Everything the bar coach measures.
enum Metric: String, CaseIterable, Codable, Hashable {
    // Shake
    case shakeRate, throwLength, shakeTime, shakeRhythm, handsOnTin, tinHeight
    // Stir
    case stirRate, stirTime, stirRhythm, elbowTravel, circleSteadiness, stirRadius
    // Pour
    case tilt, pourTime, pourMl, pourError, pourErrorAbs, startSnap, cutSnap, handSteadiness

    var unit: String {
        switch self {
        case .shakeRate: return " Hz"
        case .stirRate: return " rot/s"
        case .throwLength, .tinHeight, .elbowTravel, .stirRadius, .handSteadiness: return " cm"
        case .shakeTime, .stirTime, .pourTime, .startSnap, .cutSnap: return " s"
        case .shakeRhythm, .stirRhythm, .circleSteadiness, .handsOnTin, .pourError, .pourErrorAbs: return "%"
        case .pourMl: return " ml"
        case .tilt: return "°"
        }
    }

    func format(_ v: Double) -> String {
        switch self {
        case .shakeRate, .stirRate: return String(format: "%.1f", v) + unit
        case .shakeTime, .stirTime, .pourTime: return String(format: "%.1f", v) + unit
        case .startSnap, .cutSnap: return String(format: "%.2f", v) + unit
        case .stirRadius, .handSteadiness: return String(format: "%.1f", v) + unit
        case .tinHeight, .pourError: return (v >= 0 ? "+" : "") + Fmt.num(v) + unit
        default: return Fmt.num(v) + unit
        }
    }
}

enum Tint: String, Codable, Hashable { case lime, lavender, cyan, pink, amber }

/// One scored technique check, e.g. "Shake time 10–15 s".
struct CheckSpec: Identifiable, Hashable {
    var id: String
    var label: String
    var metric: Metric
    var lower: Double = -.infinity
    var upper: Double = .infinity
    /// How far outside the range drops credit to zero.
    var tolerance: Double
    var weight: Double = 1
    /// What Hope says when this check fails.
    var cue: String
    var tint: Tint = .lime

    func credit(for value: Double) -> Double {
        if value >= lower && value <= upper { return 1 }
        let off = value < lower ? lower - value : value - upper
        return max(0, 1 - off / max(tolerance, 0.0001))
    }

    var targetText: String {
        if lower.isFinite && upper.isFinite { return "\(metric.format(lower)) – \(metric.format(upper))" }
        if lower.isFinite { return "≥ \(metric.format(lower))" }
        if upper.isFinite { return "≤ \(metric.format(upper))" }
        return ""
    }
}

struct LiveMetricSpec: Hashable {
    var metric: Metric
    var label: String
    var tint: Tint = .lime
}

enum TechniqueKind: String, Codable, Hashable, CaseIterable { case shake, stir, pour }

/// Targets a recipe step (or the user) can set.
struct TechniqueTargets: Hashable, Codable {
    var seconds: ClosedRange<Double>?
    var ml: Double?
    var dryShake = false
}

struct TechniqueSpec: Identifiable, Hashable {
    var kind: TechniqueKind
    var name: String
    var tagline: String
    var cameraHint: String
    var symbol: String
    var phases: [String]
    var chartTitle: String
    var bigReadout: Metric
    var bigReadoutLabel: String
    var live: [LiveMetricSpec]
    var checks: [CheckSpec]
    var defaultAttempts: Int
    var difficulty: Int
    var targets: TechniqueTargets

    var id: String { kind.rawValue }

    static func == (a: TechniqueSpec, b: TechniqueSpec) -> Bool { a.kind == b.kind && a.targets == b.targets }
    func hash(into h: inout Hasher) { h.combine(kind); h.combine(targets) }

    /// The same technique with recipe-specific targets applied to its checks.
    func with(_ t: TechniqueTargets) -> TechniqueSpec {
        var s = self
        s.targets = t
        s.checks = s.checks.map { c in
            var c = c
            switch (kind, c.id) {
            case (.shake, "time"), (.stir, "time"):
                if let r = t.seconds { c.lower = r.lowerBound; c.upper = r.upperBound; c.label = "\(kind == .shake ? "Shake" : "Stir") time \(Int(r.lowerBound))–\(Int(r.upperBound)) s" }
            default: break
            }
            return c
        }
        if kind == .shake && t.dryShake { s.name = "Dry Shake" }
        return s
    }

    var targetMl: Double { targets.ml ?? 30 }
}

enum TechniqueCatalog {
    static let shake = TechniqueSpec(
        kind: .shake, name: "Shake", tagline: "Hard shake in a tin",
        cameraHint: "Face the phone from about 1.5 m with your head, shoulders and the tin in frame.",
        symbol: "waveform.path",
        phases: ["ready", "shake", "ease off", "strain"],
        chartTitle: "Tin travel", bigReadout: .shakeRate, bigReadoutLabel: "shakes per second",
        live: [
            .init(metric: .shakeRate, label: "Shake rate"),
            .init(metric: .throwLength, label: "Throw length"),
            .init(metric: .shakeTime, label: "Time", tint: .cyan),
            .init(metric: .handsOnTin, label: "Hands on tin", tint: .lavender),
            .init(metric: .tinHeight, label: "Tin vs shoulder", tint: .lavender),
            .init(metric: .shakeRhythm, label: "Rhythm variation", tint: .lavender),
        ],
        checks: [
            .init(id: "time", label: "Shake time 10–15 s", metric: .shakeTime, lower: 10, upper: 15, tolerance: 6, weight: 3,
                  cue: "Shake for a full ten to fifteen seconds to chill and dilute.", tint: .cyan),
            .init(id: "rate", label: "Hard, fast shake", metric: .shakeRate, lower: 2.5, tolerance: 1.5, weight: 2,
                  cue: "Faster and harder. Really drive the tin.", tint: .lime),
            .init(id: "throw", label: "Long throws", metric: .throwLength, lower: 15, tolerance: 10, weight: 2,
                  cue: "Use longer throws so the ice travels end to end.", tint: .lime),
            .init(id: "rhythm", label: "Steady rhythm", metric: .shakeRhythm, upper: 25, tolerance: 25, weight: 1,
                  cue: "Keep a steady rhythm all the way through.", tint: .lavender),
            .init(id: "hands", label: "Both hands on the tin", metric: .handsOnTin, lower: 80, tolerance: 40, weight: 1,
                  cue: "Keep both hands on the tin, one on each end.", tint: .lavender),
            .init(id: "height", label: "Tin at shoulder height", metric: .tinHeight, lower: -15, upper: 30, tolerance: 20, weight: 1,
                  cue: "Bring the tin up to shoulder height, over your shoulder.", tint: .amber),
        ],
        defaultAttempts: 3, difficulty: 1, targets: TechniqueTargets(seconds: 10...15))

    static let stir = TechniqueSpec(
        kind: .stir, name: "Stir", tagline: "Bar spoon in a mixing glass",
        cameraHint: "Face the phone with the mixing glass in front of you and your stirring hand clearly visible.",
        symbol: "arrow.triangle.2.circlepath",
        phases: ["ready", "stir", "slow down", "strain"],
        chartTitle: "Spoon speed", bigReadout: .stirRate, bigReadoutLabel: "rotations per second",
        live: [
            .init(metric: .stirRate, label: "Stir rate"),
            .init(metric: .stirTime, label: "Time", tint: .cyan),
            .init(metric: .stirRadius, label: "Circle size"),
            .init(metric: .elbowTravel, label: "Elbow travel", tint: .lavender),
            .init(metric: .stirRhythm, label: "Speed variation", tint: .lavender),
            .init(metric: .circleSteadiness, label: "Circle variation", tint: .lavender),
        ],
        checks: [
            .init(id: "time", label: "Stir time 20–35 s", metric: .stirTime, lower: 20, upper: 35, tolerance: 12, weight: 3,
                  cue: "Keep stirring, a good stir takes twenty to thirty seconds.", tint: .cyan),
            .init(id: "rate", label: "Smooth pace", metric: .stirRate, lower: 1.3, upper: 3.2, tolerance: 1, weight: 2,
                  cue: "Find a smooth pace, about two turns a second.", tint: .lime),
            .init(id: "rhythm", label: "Even speed", metric: .stirRhythm, upper: 30, tolerance: 30, weight: 1,
                  cue: "Keep the speed even, no sudden bursts.", tint: .lavender),
            .init(id: "arm", label: "Quiet arm", metric: .elbowTravel, upper: 8, tolerance: 10, weight: 2,
                  cue: "Stir from your fingers and keep your elbow still.", tint: .lime),
            .init(id: "circle", label: "Spoon on the glass wall", metric: .circleSteadiness, upper: 35, tolerance: 35, weight: 1,
                  cue: "Keep the back of the spoon gliding on the glass wall.", tint: .amber),
        ],
        defaultAttempts: 3, difficulty: 2, targets: TechniqueTargets(seconds: 20...35))

    static let pour = TechniqueSpec(
        kind: .pour, name: "Free Pour", tagline: "Pourer spout, by count",
        cameraHint: "Face the phone and pour across your body so the bottle tips sideways in the frame. Hand clearly visible.",
        symbol: "drop.fill",
        phases: ["ready", "tip", "pour", "cut"],
        chartTitle: "Bottle tilt", bigReadout: .pourMl, bigReadoutLabel: "poured so far",
        live: [
            .init(metric: .tilt, label: "Bottle tilt"),
            .init(metric: .pourTime, label: "Pour time", tint: .cyan),
            .init(metric: .pourError, label: "Vs target", tint: .lime),
            .init(metric: .startSnap, label: "Tip speed", tint: .lavender),
            .init(metric: .cutSnap, label: "Cut speed", tint: .lavender),
            .init(metric: .handSteadiness, label: "Hand wobble", tint: .lavender),
        ],
        checks: [
            .init(id: "accuracy", label: "On target ±8%", metric: .pourErrorAbs, upper: 8, tolerance: 25, weight: 4,
                  cue: "", tint: .lime),
            .init(id: "start", label: "Confident tip", metric: .startSnap, upper: 0.35, tolerance: 0.5, weight: 1,
                  cue: "Tip the bottle in one confident move.", tint: .lavender),
            .init(id: "cut", label: "Clean cut", metric: .cutSnap, upper: 0.3, tolerance: 0.5, weight: 1,
                  cue: "Snap the bottle back to cut the pour cleanly.", tint: .cyan),
            .init(id: "steady", label: "Steady hand", metric: .handSteadiness, upper: 1.5, tolerance: 3, weight: 1,
                  cue: "Hold the bottle steady over the tin while it flows.", tint: .amber),
        ],
        defaultAttempts: 5, difficulty: 3, targets: TechniqueTargets(ml: 30))

    /// The drills on offer. Free pour is retired (pours are jiggered); its spec stays so old sessions still read.
    static let all: [TechniqueSpec] = [shake, stir]

    static func spec(_ kind: TechniqueKind) -> TechniqueSpec {
        switch kind {
        case .shake: return shake
        case .stir: return stir
        case .pour: return pour
        }
    }
}
