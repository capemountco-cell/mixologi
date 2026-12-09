import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Upper-body joints the bar coach works with (subset of Vision's body pose).
enum Joint: String, CaseIterable, Codable, Hashable {
    case nose, neck, leftEar, rightEar
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist, leftHip, rightHip
}

/// Hand landmarks used for stirring and pour tilt (subset of Vision's hand pose).
enum HandJoint: String, CaseIterable, Codable, Hashable {
    case wrist, thumbTip, indexMCP, indexTip, middleMCP, middleTip, littleMCP
}

enum Handedness: String, Codable, CaseIterable, Identifiable {
    case right, left
    var id: String { rawValue }
    var title: String { self == .right ? "Right-handed" : "Left-handed" }
}

/// Normalized image points of the upright, mirrored camera frame (x 0…1 left→right, y 0…1 top→bottom).
struct Pose: Equatable {
    var points: [Joint: CGPoint]
    var confidence: [Joint: Float]
    var aspect: CGFloat

    init(points: [Joint: CGPoint], confidence: [Joint: Float] = [:], aspect: CGFloat = 9.0 / 16.0) {
        self.points = points
        self.confidence = confidence.isEmpty ? points.mapValues { _ in 1 } : confidence
        self.aspect = aspect
    }

    static let minConfidence: Float = 0.2

    func has(_ j: Joint) -> Bool { points[j] != nil && (confidence[j] ?? 0) >= Pose.minConfidence }

    /// Point in uniform units (x scaled by aspect) for geometry.
    func p(_ j: Joint) -> CGPoint? {
        guard has(j), let pt = points[j] else { return nil }
        return CGPoint(x: pt.x * aspect, y: pt.y)
    }

    /// Both shoulders and at least one wrist: enough to coach bar work.
    var upperBodyVisible: Bool { has(.leftShoulder) && has(.rightShoulder) && (has(.leftWrist) || has(.rightWrist)) }

    /// Joints of the arm shown on one side of the screen. Labels can flip in a mirrored frame,
    /// so the working arm is picked by where it appears, not by Vision's left/right label.
    func arm(onScreenRight: Bool) -> (shoulder: Joint, elbow: Joint, wrist: Joint) {
        let leftLabelIsOnRight: Bool = {
            if let l = points[.leftShoulder], let r = points[.rightShoulder] { return l.x > r.x }
            if let l = points[.leftWrist], let r = points[.rightWrist] { return l.x > r.x }
            return false
        }()
        let useLeftLabel = leftLabelIsOnRight == onScreenRight
        return useLeftLabel ? (.leftShoulder, .leftElbow, .leftWrist) : (.rightShoulder, .rightElbow, .rightWrist)
    }
}

struct HandPose: Equatable {
    var points: [HandJoint: CGPoint]
    var aspect: CGFloat

    func p(_ j: HandJoint) -> CGPoint? { points[j].map { CGPoint(x: $0.x * aspect, y: $0.y) } }
}

/// One analysed camera frame.
struct Frame {
    var t: TimeInterval
    var body: Pose?
    var hand: HandPose?
    /// Centimetres per uniform unit, from shoulder width.
    var cmPerUnit: Double
    /// Whether the user's working hand appears on the right of the screen.
    var workingOnScreenRight = true

    var workingArm: (shoulder: Joint, elbow: Joint, wrist: Joint)? {
        body.map { $0.arm(onScreenRight: workingOnScreenRight) }
    }
}

enum Geometry {
    /// Interior angle at b (degrees, 0…180).
    static func angle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Double {
        let x1 = Double(a.x - b.x), y1 = Double(a.y - b.y)
        let x2 = Double(c.x - b.x), y2 = Double(c.y - b.y)
        let m1 = (x1 * x1 + y1 * y1).squareRoot(), m2 = (x2 * x2 + y2 * y2).squareRoot()
        guard m1 > 1e-9, m2 > 1e-9 else { return 0 }
        let cosv = max(-1.0, min(1.0, (x1 * x2 + y1 * y2) / (m1 * m2)))
        return acos(cosv) * 180 / .pi
    }

    /// Direction of from→to in degrees (0 = right, 90 = down, y grows downward).
    static func heading(_ from: CGPoint, _ to: CGPoint) -> Double {
        atan2(Double(to.y - from.y), Double(to.x - from.x)) * 180 / .pi
    }

    /// Smallest absolute difference between two headings (0…180).
    static func headingDelta(_ a: Double, _ b: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return abs(d)
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        let dx = Double(a.x - b.x), dy = Double(a.y - b.y)
        return (dx * dx + dy * dy).squareRoot()
    }
    static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
}

enum Scale {
    /// Shoulder width (biacromial) is about 23% of body height.
    static let shoulderShareOfHeight = 0.23

    static func cmPerUnit(_ pose: Pose?, heightCm: Double) -> Double? {
        guard let pose, let l = pose.p(.leftShoulder), let r = pose.p(.rightShoulder) else { return nil }
        let w = Geometry.distance(l, r)
        guard w > 0.02 else { return nil }
        return heightCm * shoulderShareOfHeight / w
    }
}

/// Exponential smoothing per joint: steadier overlay without visible lag.
struct PoseSmoother {
    var alpha: CGFloat
    private var last: [Joint: CGPoint] = [:]

    init(alpha: CGFloat = 0.6) { self.alpha = alpha }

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

/// Simple statistics helpers.
enum Stat {
    static func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
    static func std(_ v: [Double]) -> Double {
        guard v.count > 1 else { return 0 }
        let m = mean(v)
        return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count - 1)).squareRoot()
    }
    /// Coefficient of variation in percent.
    static func cv(_ v: [Double]) -> Double {
        let m = mean(v)
        return abs(m) < 1e-9 ? 0 : std(v) / abs(m) * 100
    }
    static func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

enum HandPicker {
    /// Picks the working hand: the one closest to the body's working wrist, otherwise the one on the working side of the screen.
    static func pick(_ hands: [HandPose], body: Pose?, workingOnScreenRight: Bool) -> HandPose? {
        guard !hands.isEmpty else { return nil }
        if hands.count == 1 { return hands[0] }
        if let body, let w = body.points[body.arm(onScreenRight: workingOnScreenRight).wrist], body.has(body.arm(onScreenRight: workingOnScreenRight).wrist) {
            return hands.min { a, b in
                Geometry.distance(a.points[.wrist] ?? .zero, w) < Geometry.distance(b.points[.wrist] ?? .zero, w)
            }
        }
        let sorted = hands.sorted { ($0.points[.wrist]?.x ?? 0) < ($1.points[.wrist]?.x ?? 0) }
        return workingOnScreenRight ? sorted.last : sorted.first
    }
}
