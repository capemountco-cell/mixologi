import Foundation
import CoreGraphics

/// Body joints the coach works with (a subset of Vision's 19-point body pose).
enum Joint: String, CaseIterable, Codable, Hashable {
    case nose, leftEye, rightEye, leftEar, rightEar, neck
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
    case leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle, root
}

enum BodySide: String, Codable { case left, right }

/// One detected pose. Points are normalized image coordinates of the (already mirrored, upright)
/// camera frame: x 0...1 left→right, y 0...1 top→bottom.
struct Pose: Equatable {
    var points: [Joint: CGPoint]
    var confidence: [Joint: Float]
    /// Frame width / height, so angles are measured in real proportions.
    var aspect: CGFloat
    var timestamp: TimeInterval

    init(points: [Joint: CGPoint], confidence: [Joint: Float] = [:], aspect: CGFloat = 9.0 / 16.0, timestamp: TimeInterval = 0) {
        self.points = points
        self.confidence = confidence.isEmpty ? points.mapValues { _ in 1 } : confidence
        self.aspect = aspect
        self.timestamp = timestamp
    }

    static let minConfidence: Float = 0.25

    func has(_ j: Joint) -> Bool { points[j] != nil && (confidence[j] ?? 0) >= Pose.minConfidence }

    /// Point in uniform units (x scaled by aspect, y down) for geometry.
    func p(_ j: Joint) -> CGPoint? {
        guard has(j), let pt = points[j] else { return nil }
        return CGPoint(x: pt.x * aspect, y: pt.y)
    }

    /// The side facing the camera more clearly (side-view exercises).
    var dominantSide: BodySide {
        let l: [Joint] = [.leftShoulder, .leftElbow, .leftWrist, .leftHip, .leftKnee, .leftAnkle]
        let r: [Joint] = [.rightShoulder, .rightElbow, .rightWrist, .rightHip, .rightKnee, .rightAnkle]
        let ls = l.reduce(Float(0)) { $0 + (confidence[$1] ?? 0) }
        let rs = r.reduce(Float(0)) { $0 + (confidence[$1] ?? 0) }
        return ls >= rs ? .left : .right
    }

    /// True when head-to-ankles is visible, which every exercise needs.
    var fullBodyVisible: Bool {
        let s = dominantSide
        let need: [Joint] = s == .left
            ? [.leftShoulder, .leftHip, .leftKnee, .leftAnkle]
            : [.rightShoulder, .rightHip, .rightKnee, .rightAnkle]
        return need.allSatisfy { has($0) } && (has(.nose) || has(.neck))
    }
}

extension Joint {
    static func shoulder(_ s: BodySide) -> Joint { s == .left ? .leftShoulder : .rightShoulder }
    static func elbow(_ s: BodySide) -> Joint { s == .left ? .leftElbow : .rightElbow }
    static func wrist(_ s: BodySide) -> Joint { s == .left ? .leftWrist : .rightWrist }
    static func hip(_ s: BodySide) -> Joint { s == .left ? .leftHip : .rightHip }
    static func knee(_ s: BodySide) -> Joint { s == .left ? .leftKnee : .rightKnee }
    static func ankle(_ s: BodySide) -> Joint { s == .left ? .leftAnkle : .rightAnkle }
    static func ear(_ s: BodySide) -> Joint { s == .left ? .leftEar : .rightEar }
}

enum Geometry {
    /// Interior angle at b (degrees, 0...180).
    static func angle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Double {
        let v1 = CGVector(dx: a.x - b.x, dy: a.y - b.y)
        let v2 = CGVector(dx: c.x - b.x, dy: c.y - b.y)
        let m1 = hypot(v1.dx, v1.dy), m2 = hypot(v2.dx, v2.dy)
        guard m1 > 1e-6, m2 > 1e-6 else { return 0 }
        let cosv = max(-1, min(1, (v1.dx * v2.dx + v1.dy * v2.dy) / (m1 * m2)))
        return Double(acos(cosv)) * 180 / .pi
    }

    /// Angle of the segment from→to measured against straight up (degrees, 0...180).
    static func fromVerticalUp(_ from: CGPoint, _ to: CGPoint) -> Double {
        angle(CGPoint(x: from.x, y: from.y - 1), from, to)
    }

    /// Angle of the segment from→to measured against straight down (degrees, 0...180).
    static func fromVerticalDown(_ from: CGPoint, _ to: CGPoint) -> Double {
        angle(CGPoint(x: from.x, y: from.y + 1), from, to)
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
}

/// Everything the coach measures on one frame.
enum Metric: String, CaseIterable, Codable, Hashable {
    case knee, frontKnee, backKnee, hip, elbow, torsoLean, forearmFromVertical, armFromVertical, upperArmFromVertical
    case bodyLine, barOverMidfoot, barVsShoulder, hipHeight
    // Rep-level timing, filled in when a rep completes.
    case repTime, lowerTime, riseTime
}

struct FrameMetrics {
    var values: [Metric: Double] = [:]
    /// cm per uniform unit, from the user's height.
    var cmPerUnit: Double = 0
    /// Height (cm, up is positive, relative to ankle) of the joint whose speed is tracked.
    var trackedHeightCm: Double?
    subscript(_ m: Metric) -> Double? {
        get { values[m] }
        set { values[m] = newValue }
    }
}

enum MetricsCalculator {
    /// Standing shoulder-to-ankle segment length is about 78% of body height.
    static let segmentShareOfHeight = 0.78

    static func compute(_ pose: Pose, heightCm: Double, speedJoint: Joint.Kind) -> FrameMetrics {
        var m = FrameMetrics()
        let s = pose.dominantSide
        let sh = pose.p(.shoulder(s)), el = pose.p(.elbow(s)), wr = pose.p(.wrist(s))
        let hp = pose.p(.hip(s)), kn = pose.p(.knee(s)), an = pose.p(.ankle(s))
        let other: BodySide = s == .left ? .right : .left

        if let sh, let hp, let kn, let an {
            let seg = Geometry.distance(sh, hp) + Geometry.distance(hp, kn) + Geometry.distance(kn, an)
            if seg > 0.05 { m.cmPerUnit = heightCm * segmentShareOfHeight / Double(seg) }
        }
        if let hp, let kn, let an { m[.knee] = Geometry.angle(hp, kn, an) }
        // Both knees (lunges): the more bent knee is the front one.
        let k1 = m[.knee]
        var k2: Double?
        if let h2 = pose.p(.hip(other)), let k = pose.p(.knee(other)), let a = pose.p(.ankle(other)) {
            k2 = Geometry.angle(h2, k, a)
        }
        if let k1, let k2 { m[.frontKnee] = min(k1, k2); m[.backKnee] = max(k1, k2) }
        else if let k1 { m[.frontKnee] = k1 }
        if let sh, let hp, let kn { m[.hip] = Geometry.angle(sh, hp, kn) }
        if let sh, let el, let wr { m[.elbow] = Geometry.angle(sh, el, wr) }
        if let sh, let hp { m[.torsoLean] = Geometry.fromVerticalUp(hp, sh) }
        if let el, let wr {
            // Forearm vs vertical regardless of whether the hand is above or below the elbow.
            let up = Geometry.fromVerticalUp(el, wr)
            m[.forearmFromVertical] = min(up, 180 - up)
        }
        if let sh, let wr { m[.armFromVertical] = Geometry.fromVerticalUp(sh, wr) }
        if let sh, let el { m[.upperArmFromVertical] = Geometry.fromVerticalDown(sh, el) }
        if let sh, let hp, let an { m[.bodyLine] = Geometry.angle(sh, hp, an) }

        if m.cmPerUnit > 0 {
            let cm = m.cmPerUnit
            if let wr, let an {
                // Positive = hands forward of midfoot (toward where the nose points).
                let facing: CGFloat = {
                    if let n = pose.p(.nose), let sh { return n.x >= sh.x ? 1 : -1 }
                    return 1
                }()
                m[.barOverMidfoot] = Double((wr.x - an.x) * facing) * cm
            }
            if let wr, let sh { m[.barVsShoulder] = Double(sh.y - wr.y) * cm }
            if let hp, let an { m[.hipHeight] = Double(an.y - hp.y) * cm }
            let tracked: CGPoint? = {
                switch speedJoint {
                case .wrist: return wr
                case .hip: return hp
                case .shoulder: return sh
                }
            }()
            if let tracked, let an { m.trackedHeightCm = Double(an.y - tracked.y) * cm }
        }
        return m
    }
}

extension Joint {
    /// Which body point's vertical speed an exercise reports.
    enum Kind: String, Codable { case wrist, hip, shoulder }
}

/// Exponential smoothing per joint to steady the skeleton without adding visible lag.
struct PoseSmoother {
    var alpha: CGFloat
    private var last: [Joint: CGPoint] = [:]

    init(alpha: CGFloat = 0.55) { self.alpha = alpha }

    mutating func smooth(_ pose: Pose) -> Pose {
        var out = pose
        for (j, p) in pose.points where pose.has(j) {
            if let prev = last[j] {
                let q = CGPoint(x: prev.x + alpha * (p.x - prev.x), y: prev.y + alpha * (p.y - prev.y))
                out.points[j] = q
                last[j] = q
            } else {
                last[j] = p
            }
        }
        return out
    }

    mutating func reset() { last.removeAll() }
}
