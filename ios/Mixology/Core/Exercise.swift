import Foundation

/// How a rep-level value is taken from the frames of one rep.
enum Aggregate: String, Codable {
    case min, max, atPeak, atStart, rep
}

/// One scored form check (e.g. "Dip depth, knee").
struct CheckSpec: Identifiable, Hashable {
    var id: String
    var label: String
    var metric: Metric
    var aggregate: Aggregate
    /// Pass range (inclusive).
    var lower: Double = -.infinity
    var upper: Double = .infinity
    /// How far outside the range drops credit to zero.
    var tolerance: Double
    var weight: Double = 1
    /// Spoken/visible correction when this check fails.
    var cue: String
    /// Square colour in the checks list.
    var tint: Tint = .lime

    func credit(for value: Double) -> Double {
        if value >= lower && value <= upper { return 1 }
        let off = value < lower ? lower - value : value - upper
        return max(0, 1 - off / max(tolerance, 0.0001))
    }

    var targetText: String {
        let u = metric.unit
        if lower.isFinite && upper.isFinite { return "\(Fmt.num(lower))–\(Fmt.num(upper))\(u)" }
        if lower.isFinite { return "≥ \(Fmt.num(lower))\(u)" }
        if upper.isFinite { return "≤ \(Fmt.num(upper))\(u)" }
        return ""
    }
}

enum Tint: String, Codable, Hashable { case lime, lavender, cyan, pink, amber }

/// A live readout row with a numbered badge drawn on the body.
struct LiveMetricSpec: Hashable {
    var metric: Metric
    var label: String
    /// Joint the numbered badge is drawn next to; nil = no badge (dot in list).
    var anchor: Anchor?
    var tint: Tint = .lime

    enum Anchor: String, Hashable { case elbow, torso, hip, knee, wrist, shoulder }
}

struct ExerciseSpec: Identifiable, Hashable {
    var id: String
    var name: String
    var tagline: String
    var cameraHint: String
    var symbol: String
    /// Phase names in order: at rest, moving toward full range, at full range, returning.
    var phases: [String]
    var signal: Metric
    /// Signal value at rest and at full range of motion (height-relative values are scaled at runtime).
    var restValue: Double
    var peakValue: Double
    /// When true, rest/peak are fractions of body height in cm (e.g. bar height above shoulder).
    var signalScalesWithHeight = false
    var speedJoint: Joint.Kind
    var chartTitle: String
    var bigReadout: Metric?
    var bigReadoutLabel: String
    var live: [LiveMetricSpec]
    var checks: [CheckSpec]
    var defaultTarget: Int
    var difficulty: Int

    static func == (a: ExerciseSpec, b: ExerciseSpec) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    func rest(heightCm: Double) -> Double { signalScalesWithHeight ? restValue * heightCm : restValue }
    func peak(heightCm: Double) -> Double { signalScalesWithHeight ? peakValue * heightCm : peakValue }
}

extension Metric {
    var unit: String {
        switch self {
        case .barOverMidfoot, .barVsShoulder, .hipHeight: return " cm"
        case .repTime, .lowerTime, .riseTime: return " s"
        default: return "°"
        }
    }

    func format(_ v: Double) -> String {
        switch self {
        case .barVsShoulder: return (v >= 0 ? "+" : "") + Fmt.num(v) + unit
        case .repTime, .lowerTime, .riseTime: return String(format: "%.1f", v) + unit
        default: return Fmt.num(v) + unit
        }
    }
}

enum ExerciseCatalog {
    static let squat = ExerciseSpec(
        id: "squat", name: "Squat", tagline: "Bodyweight or goblet squat",
        cameraHint: "Stand side-on to the phone, about 2.5 m away, whole body in frame.",
        symbol: "figure.strengthtraining.functional",
        phases: ["stand", "descend", "bottom", "drive"],
        signal: .knee, restValue: 165, peakValue: 95, speedJoint: .hip,
        chartTitle: "Knee angle", bigReadout: .knee, bigReadoutLabel: "knee angle now",
        live: [
            .init(metric: .knee, label: "Knee", anchor: .knee),
            .init(metric: .torsoLean, label: "Torso lean", anchor: .torso),
            .init(metric: .hip, label: "Hip", anchor: .hip),
            .init(metric: .hipHeight, label: "Hip height", anchor: nil, tint: .lavender),
        ],
        checks: [
            .init(id: "depth", label: "Depth, knee", metric: .knee, aggregate: .min, upper: 100, tolerance: 30, weight: 3,
                  cue: "Sit a little deeper, hips down to knee height.", tint: .lavender),
            .init(id: "torso", label: "Chest up at the bottom", metric: .torsoLean, aggregate: .max, upper: 45, tolerance: 20, weight: 2,
                  cue: "Keep your chest up and proud.", tint: .lime),
            .init(id: "lockout", label: "Stand tall at the top", metric: .knee, aggregate: .atStart, lower: 160, tolerance: 20, weight: 1,
                  cue: "Stand all the way up and squeeze your glutes.", tint: .cyan),
            .init(id: "tempo", label: "Controlled lowering", metric: .riseTime, aggregate: .rep, lower: 0.6, tolerance: 0.5, weight: 1,
                  cue: "Slow down on the way down, two counts.", tint: .amber),
        ],
        defaultTarget: 10, difficulty: 1)

    static let pushPress = ExerciseSpec(
        id: "pushpress", name: "Push Press", tagline: "Dumbbell, barbell or kettlebell overhead",
        cameraHint: "Stand side-on, weights racked at the shoulders, whole body and arms overhead in frame.",
        symbol: "figure.cross.training",
        phases: ["dip", "press", "lockout", "lower"],
        signal: .barVsShoulder, restValue: 0.03, peakValue: 0.27, signalScalesWithHeight: true, speedJoint: .wrist,
        chartTitle: "Bar height vs shoulder", bigReadout: nil, bigReadoutLabel: "bar speed now",
        live: [
            .init(metric: .elbow, label: "Elbow", anchor: .elbow),
            .init(metric: .torsoLean, label: "Torso back", anchor: .torso),
            .init(metric: .hip, label: "Hip", anchor: .hip),
            .init(metric: .knee, label: "Knee", anchor: .knee),
            .init(metric: .forearmFromVertical, label: "Forearm from vertical", anchor: nil, tint: .lavender),
            .init(metric: .barOverMidfoot, label: "Bar vs midfoot", anchor: nil, tint: .lime),
            .init(metric: .barVsShoulder, label: "Bar vs shoulder", anchor: nil, tint: .lavender),
        ],
        checks: [
            .init(id: "dipTorso", label: "Torso vertical in the dip", metric: .torsoLean, aggregate: .max, upper: 12, tolerance: 15, weight: 2,
                  cue: "Keep your torso tall in the dip, knees forward not hips back.", tint: .lime),
            .init(id: "dipDepth", label: "Dip depth, knee", metric: .knee, aggregate: .min, lower: 110, upper: 160, tolerance: 25, weight: 2,
                  cue: "Short, sharp dip. Just a quarter bend of the knees.", tint: .lavender),
            .init(id: "lockout", label: "Elbow lockout", metric: .elbow, aggregate: .max, lower: 160, tolerance: 25, weight: 2,
                  cue: "Punch all the way up and lock your elbows.", tint: .cyan),
            .init(id: "armVertical", label: "Arm vertical at the top", metric: .armFromVertical, aggregate: .atPeak, upper: 15, tolerance: 20, weight: 1,
                  cue: "Finish with your arms by your ears, straight up.", tint: .lime),
            .init(id: "barMidfoot", label: "Bar over midfoot at the top", metric: .barOverMidfoot, aggregate: .atPeak, lower: -8, upper: 8, tolerance: 15, weight: 2,
                  cue: "Push your head through so the weight stacks over your midfoot.", tint: .lime),
            .init(id: "leanBack", label: "Lean-back at the top", metric: .torsoLean, aggregate: .atPeak, upper: 10, tolerance: 15, weight: 1,
                  cue: "Squeeze your glutes and ribs down, don't lean back.", tint: .pink),
            .init(id: "rack", label: "Forearm vertical in the rack", metric: .forearmFromVertical, aggregate: .atStart, upper: 20, tolerance: 25, weight: 1,
                  cue: "Stack your wrists over your elbows in the rack.", tint: .lavender),
            .init(id: "lowering", label: "Lowering time", metric: .lowerTime, aggregate: .rep, lower: 0.7, tolerance: 0.5, weight: 1,
                  cue: "Control the weight back down to your shoulders.", tint: .amber),
        ],
        defaultTarget: 8, difficulty: 3)

    static let lunge = ExerciseSpec(
        id: "lunge", name: "Reverse Lunge", tagline: "Alternate legs, step back",
        cameraHint: "Stand side-on with room to step back, whole body in frame.",
        symbol: "figure.step.training",
        phases: ["stand", "step down", "bottom", "drive"],
        signal: .frontKnee, restValue: 165, peakValue: 100, speedJoint: .hip,
        chartTitle: "Front knee angle", bigReadout: .frontKnee, bigReadoutLabel: "front knee now",
        live: [
            .init(metric: .frontKnee, label: "Front knee", anchor: .knee),
            .init(metric: .torsoLean, label: "Torso lean", anchor: .torso),
            .init(metric: .backKnee, label: "Back knee", anchor: nil, tint: .lavender),
            .init(metric: .hipHeight, label: "Hip height", anchor: nil, tint: .lavender),
        ],
        checks: [
            .init(id: "depth", label: "Front knee to 90°", metric: .frontKnee, aggregate: .min, upper: 105, tolerance: 30, weight: 3,
                  cue: "Drop your back knee closer to the floor.", tint: .lavender),
            .init(id: "torso", label: "Torso upright", metric: .torsoLean, aggregate: .max, upper: 20, tolerance: 20, weight: 2,
                  cue: "Stay tall through your chest as you lower.", tint: .lime),
            .init(id: "stand", label: "Full stand between reps", metric: .frontKnee, aggregate: .atStart, lower: 158, tolerance: 20, weight: 1,
                  cue: "Come all the way back to standing.", tint: .cyan),
            .init(id: "tempo", label: "Controlled descent", metric: .riseTime, aggregate: .rep, lower: 0.5, tolerance: 0.4, weight: 1,
                  cue: "Lower with control, no dropping.", tint: .amber),
        ],
        defaultTarget: 10, difficulty: 2)

    static let pushUp = ExerciseSpec(
        id: "pushup", name: "Push-up", tagline: "Full or from the knees",
        cameraHint: "Put the phone on the floor side-on, about 2 m away, whole body in frame.",
        symbol: "figure.core.training",
        phases: ["top", "lower", "bottom", "push"],
        signal: .elbow, restValue: 160, peakValue: 95, speedJoint: .shoulder,
        chartTitle: "Elbow angle", bigReadout: .elbow, bigReadoutLabel: "elbow angle now",
        live: [
            .init(metric: .elbow, label: "Elbow", anchor: .elbow),
            .init(metric: .bodyLine, label: "Body line", anchor: .hip),
            .init(metric: .upperArmFromVertical, label: "Upper arm", anchor: nil, tint: .lavender),
        ],
        checks: [
            .init(id: "depth", label: "Chest to the floor", metric: .elbow, aggregate: .min, upper: 95, tolerance: 30, weight: 3,
                  cue: "Lower your chest all the way, elbows to 90 degrees.", tint: .lavender),
            .init(id: "line", label: "Straight body line", metric: .bodyLine, aggregate: .min, lower: 160, tolerance: 20, weight: 2,
                  cue: "Brace your core and keep your hips in line.", tint: .lime),
            .init(id: "lockout", label: "Arms straight at the top", metric: .elbow, aggregate: .atStart, lower: 155, tolerance: 20, weight: 1,
                  cue: "Push all the way up and lock out.", tint: .cyan),
            .init(id: "tempo", label: "Controlled lowering", metric: .riseTime, aggregate: .rep, lower: 0.5, tolerance: 0.4, weight: 1,
                  cue: "Take your time on the way down.", tint: .amber),
        ],
        defaultTarget: 10, difficulty: 2)

    static let curl = ExerciseSpec(
        id: "curl", name: "Biceps Curl", tagline: "Dumbbells or a band",
        cameraHint: "Stand side-on, about 2 m away, whole body in frame.",
        symbol: "dumbbell.fill",
        phases: ["down", "curl", "squeeze", "lower"],
        signal: .elbow, restValue: 150, peakValue: 60, speedJoint: .wrist,
        chartTitle: "Elbow angle", bigReadout: .elbow, bigReadoutLabel: "elbow angle now",
        live: [
            .init(metric: .elbow, label: "Elbow", anchor: .elbow),
            .init(metric: .upperArmFromVertical, label: "Upper arm drift", anchor: .shoulder, tint: .lavender),
            .init(metric: .torsoLean, label: "Torso sway", anchor: .torso),
        ],
        checks: [
            .init(id: "top", label: "Full curl", metric: .elbow, aggregate: .min, upper: 60, tolerance: 30, weight: 2,
                  cue: "Curl all the way up and squeeze.", tint: .lavender),
            .init(id: "bottom", label: "Full extension", metric: .elbow, aggregate: .atStart, lower: 145, tolerance: 25, weight: 2,
                  cue: "Straighten your arms fully at the bottom.", tint: .cyan),
            .init(id: "elbowPinned", label: "Elbows pinned", metric: .upperArmFromVertical, aggregate: .max, upper: 25, tolerance: 20, weight: 2,
                  cue: "Keep your elbows glued to your sides.", tint: .lime),
            .init(id: "sway", label: "No body swing", metric: .torsoLean, aggregate: .max, upper: 10, tolerance: 12, weight: 1,
                  cue: "No swinging, keep your body still.", tint: .pink),
        ],
        defaultTarget: 12, difficulty: 1)

    static let all: [ExerciseSpec] = [squat, pushPress, lunge, pushUp, curl]

    static func by(id: String) -> ExerciseSpec? { all.first { $0.id == id } }
}
