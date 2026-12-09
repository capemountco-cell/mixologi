import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

struct CheckResult: Identifiable, Hashable, Codable {
    var id: String
    var label: String
    var value: Double
    var credit: Double
    var passed: Bool { credit >= 0.999 }
}

/// One scored attempt: a shake, a stir or a pour.
struct AttemptResult: Identifiable, Hashable {
    var id: Int { index }
    var index: Int
    var kind: TechniqueKind
    var score: Int
    var checks: [CheckResult]
    var values: [Metric: Double]
    var duration: Double
    var endTime: TimeInterval

    /// The failed check that cost the most points.
    func worstFault(in spec: TechniqueSpec) -> CheckSpec? {
        let byId = Dictionary(uniqueKeysWithValues: spec.checks.map { ($0.id, $0) })
        return checks.filter { !$0.passed }
            .compactMap { r in byId[r.id].map { ($0, (1 - r.credit) * $0.weight) } }
            .max { $0.1 < $1.1 }?.0
    }

    /// Short summary shown on cards and history ("31 ml", "12.4 s · 3.1 Hz").
    var headline: String {
        switch kind {
        case .pour: return values[.pourMl].map { "\(Fmt.num($0)) ml" } ?? ""
        case .shake: return String(format: "%.1f s · %.1f Hz", values[.shakeTime] ?? 0, values[.shakeRate] ?? 0)
        case .stir: return String(format: "%.0f s · %.1f/s", values[.stirTime] ?? 0, values[.stirRate] ?? 0)
        }
    }
}

struct AnalyzerSnapshot {
    var phaseIndex = 0
    var live: [Metric: Double] = [:]
    /// Value plotted on the live chart.
    var chartValue: Double?
    var active = false
    /// Where the tracked point is (normalized frame coords) for the motion trail.
    var trackedPoint: CGPoint?
}

enum Scorer {
    static func score(_ spec: TechniqueSpec, values: [Metric: Double]) -> (Int, [CheckResult]) {
        var results: [CheckResult] = []
        var earned = 0.0, total = 0.0
        for c in spec.checks {
            guard let v = values[c.metric], v.isFinite else { continue }
            let credit = c.credit(for: v)
            results.append(CheckResult(id: c.id, label: c.label, value: v, credit: credit))
            earned += credit * c.weight
            total += c.weight
        }
        let score = total > 0 ? Int((earned / total * 100).rounded()) : 0
        return (max(0, min(100, score)), results)
    }
}

protocol TechniqueAnalyzer: AnyObject {
    var spec: TechniqueSpec { get }
    var snapshot: AnalyzerSnapshot { get }
    var attempts: [AttemptResult] { get }
    /// Feed one frame; returns an attempt when one finishes on this frame.
    func process(_ frame: Frame) -> AttemptResult?
    func reset()
}

enum AnalyzerFactory {
    static func make(_ spec: TechniqueSpec, flowMlPerSec: Double) -> TechniqueAnalyzer {
        switch spec.kind {
        case .shake: return ShakeAnalyzer(spec: spec)
        case .stir: return StirAnalyzer(spec: spec)
        case .pour: return PourAnalyzer(spec: spec, flowMlPerSec: flowMlPerSec)
        }
    }
}

private func cm(_ p: CGPoint, _ scale: Double) -> CGPoint { CGPoint(x: Double(p.x) * scale, y: Double(p.y) * scale) }

// MARK: - Shake

/// Finds the shaking axis, then measures frequency (zero crossings), throw length and rhythm.
final class ShakeAnalyzer: TechniqueAnalyzer {
    let spec: TechniqueSpec
    private(set) var snapshot = AnalyzerSnapshot()
    private(set) var attempts: [AttemptResult] = []

    var minThrow = 6.0, minRate = 1.2, endAfter = 0.7, minDuration = 2.0
    private var buf: [(t: Double, p: CGPoint)] = []
    private var crossings: [Double] = []
    private var allCrossings: [Double] = []
    private var sign = 0
    private var start: Double?
    private var lastActive = 0.0
    private var rates: [Double] = [], throws_: [Double] = [], heights: [Double] = [], together: [Bool] = []
    private var doneAt: Double?

    init(spec: TechniqueSpec) { self.spec = spec }

    func process(_ f: Frame) -> AttemptResult? {
        guard let body = f.body, let arm = f.workingArm else { return nil }
        let scale = f.cmPerUnit
        let lw = body.p(.leftWrist), rw = body.p(.rightWrist)
        var point: CGPoint?
        var isTogether = false
        if let lw, let rw {
            isTogether = Geometry.distance(lw, rw) * scale <= 28
            point = isTogether ? Geometry.mid(lw, rw) : body.p(arm.wrist)
        } else { point = lw ?? rw }
        guard let pt = point else { return nil }
        snapshot.trackedPoint = CGPoint(x: pt.x / body.aspect, y: pt.y)
        let p = cm(pt, scale)
        let t = f.t
        buf.append((t, p))
        buf.removeAll { t - $0.t > 1.2 }

        // Principal axis of recent motion.
        let mx = buf.map { Double($0.p.x) }, my = buf.map { Double($0.p.y) }
        let cx = Stat.mean(mx), cy = Stat.mean(my)
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for i in buf.indices { let dx = mx[i] - cx, dy = my[i] - cy; sxx += dx * dx; syy += dy * dy; sxy += dx * dy }
        let phi = 0.5 * atan2(2 * sxy, sxx - syy)
        var ux = cos(phi), uy = sin(phi)
        // Keep a consistent direction (pointing up) so the sign of the projection doesn't flip.
        if uy > 0 || (abs(uy) < 1e-6 && ux < 0) { ux = -ux; uy = -uy }
        let proj: (CGPoint) -> Double = { q in
            let dx = Double(q.x) - cx, dy = Double(q.y) - cy
            return dx * ux + dy * uy
        }
        let recent = buf.filter { t - $0.t <= 0.8 }.map { proj($0.p) }
        let amplitude = (recent.max() ?? 0) - (recent.min() ?? 0)
        let s = proj(p)

        // Upward zero crossings with hysteresis.
        let h = max(1.5, amplitude * 0.2)
        if s > h && sign <= 0 { if sign < 0 { crossings.append(t); allCrossings.append(t) }; sign = 1 }
        else if s < -h && sign >= 0 { sign = -1 }
        crossings.removeAll { t - $0 > 2.5 }
        if start == nil { allCrossings.removeAll { t - $0 > 3 } }
        let periods = zip(crossings.dropFirst(), crossings).map { $0 - $1 }
        let rate = periods.isEmpty ? 0 : 1 / Stat.median(periods)
        let fresh = (crossings.last.map { t - $0 < 0.9 } ?? false)
        let active = amplitude >= minThrow && rate >= minRate && fresh

        // Tin height vs shoulder line (cm, up positive).
        var height: Double?
        if let ls = body.p(.leftShoulder), let rs = body.p(.rightShoulder) {
            height = (Double((ls.y + rs.y) / 2) - Double(pt.y)) * scale
        }

        snapshot.chartValue = s
        snapshot.live[.shakeRate] = rate
        snapshot.live[.throwLength] = amplitude
        if let height { snapshot.live[.tinHeight] = height }
        snapshot.live[.handsOnTin] = isTogether ? 100 : 0

        var finished: AttemptResult?
        if active {
            if start == nil { start = t; rates = []; throws_ = []; heights = []; together = [] }
            lastActive = t
            rates.append(rate); throws_.append(amplitude); together.append(isTogether)
            if let height { heights.append(height) }
            doneAt = nil
        }
        if let st = start {
            snapshot.live[.shakeTime] = lastActive - st
            snapshot.live[.shakeRhythm] = Stat.cv(periods)
            if !active && t - lastActive >= endAfter {
                start = nil
                let duration = lastActive - st
                if duration >= minDuration {
                    let values: [Metric: Double] = [
                        .shakeTime: duration,
                        .shakeRate: Stat.median(rates),
                        .throwLength: Stat.median(throws_),
                        .shakeRhythm: Stat.cv(Self.periods(allCrossings.filter { $0 >= st - 0.5 && $0 <= lastActive + 0.1 })),
                        .handsOnTin: Double(together.filter { $0 }.count) / Double(max(1, together.count)) * 100,
                        .tinHeight: Stat.mean(heights),
                    ]
                    finished = finish(values: values, duration: duration, t: t)
                }
            }
        }
        snapshot.active = start != nil
        if start == nil { snapshot.phaseIndex = (doneAt.map { t - $0 < 2 } ?? false) ? 3 : 0 }
        else { snapshot.phaseIndex = active ? 1 : 2 }
        return finished
    }

    static func periods(_ c: [Double]) -> [Double] { zip(c.dropFirst(), c).map { $0 - $1 } }

    private func finish(values: [Metric: Double], duration: Double, t: Double) -> AttemptResult {
        allCrossings.removeAll()
        let (score, checks) = Scorer.score(spec, values: values)
        let r = AttemptResult(index: attempts.count + 1, kind: .shake, score: score, checks: checks, values: values, duration: duration, endTime: t)
        attempts.append(r)
        doneAt = t
        return r
    }

    func reset() {
        attempts = []; buf = []; crossings = []; allCrossings = []; sign = 0; start = nil; doneAt = nil; snapshot = AnalyzerSnapshot()
    }
}

// MARK: - Stir

/// Tracks the fingertip (or wrist) around its moving centre to get rotations per second and circle size.
final class StirAnalyzer: TechniqueAnalyzer {
    let spec: TechniqueSpec
    private(set) var snapshot = AnalyzerSnapshot()
    private(set) var attempts: [AttemptResult] = []

    var minRate = 0.6, maxRate = 6.0, minRadius = 0.5, endAfter = 1.0, minDuration = 3.0
    private var buf: [(t: Double, p: CGPoint)] = []
    private var lastAngle: Double?
    private var lastT: Double?
    private var omega = 0.0
    private var start: Double?
    private var lastActive = 0.0
    private var rates: [Double] = [], radii: [Double] = [], elbows: [CGPoint] = []
    private var doneAt: Double?

    init(spec: TechniqueSpec) { self.spec = spec }

    func process(_ f: Frame) -> AttemptResult? {
        let scale = f.cmPerUnit
        var pt: CGPoint?
        var aspect: CGFloat = f.body?.aspect ?? f.hand?.aspect ?? 1
        if let h = f.hand, let tip = h.p(.indexTip) ?? h.p(.middleTip) ?? h.p(.wrist) { pt = tip; aspect = h.aspect }
        else if let b = f.body, let arm = f.workingArm { pt = b.p(arm.wrist) }
        guard let raw = pt else { return nil }
        snapshot.trackedPoint = CGPoint(x: raw.x / aspect, y: raw.y)
        let p = cm(raw, scale)
        let t = f.t
        buf.append((t, p))
        buf.removeAll { t - $0.t > 0.8 }
        let cx = Stat.mean(buf.map { Double($0.p.x) }), cy = Stat.mean(buf.map { Double($0.p.y) })
        let dx = Double(p.x) - cx, dy = Double(p.y) - cy
        let radius = (dx * dx + dy * dy).squareRoot()
        let angle = atan2(dy, dx)
        if let la = lastAngle, let lt = lastT, t > lt, radius > 0.2 {
            var d = angle - la
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            omega += 0.3 * (d / (t - lt) - omega)
        } else {
            omega *= 0.7 // hand at rest: let the speed fall away
        }
        lastAngle = angle
        lastT = t
        let rate = abs(omega) / (2 * .pi)
        let active = rate >= minRate && rate <= maxRate && radius >= minRadius && buf.count >= 6

        snapshot.chartValue = rate
        snapshot.live[.stirRate] = rate
        snapshot.live[.stirRadius] = radius

        var finished: AttemptResult?
        if active {
            if start == nil { start = t; rates = []; radii = []; elbows = [] }
            lastActive = t
            rates.append(rate); radii.append(radius)
            if let b = f.body, let arm = f.workingArm, let e = b.p(arm.elbow) { elbows.append(cm(e, scale)) }
            doneAt = nil
        }
        if let st = start {
            snapshot.live[.stirTime] = lastActive - st
            snapshot.live[.stirRhythm] = Stat.cv(rates)
            snapshot.live[.circleSteadiness] = Stat.cv(radii)
            snapshot.live[.elbowTravel] = Self.travel(elbows)
            if !active && t - lastActive >= endAfter {
                start = nil
                let duration = lastActive - st
                if duration >= minDuration {
                    var values: [Metric: Double] = [
                        .stirTime: duration, .stirRate: Stat.median(rates), .stirRhythm: Stat.cv(rates),
                        .circleSteadiness: Stat.cv(radii), .stirRadius: Stat.median(radii),
                    ]
                    if !elbows.isEmpty { values[.elbowTravel] = Self.travel(elbows) }
                    let (score, checks) = Scorer.score(spec, values: values)
                    let r = AttemptResult(index: attempts.count + 1, kind: .stir, score: score, checks: checks, values: values, duration: duration, endTime: t)
                    attempts.append(r)
                    doneAt = t
                    finished = r
                }
            }
        }
        snapshot.active = start != nil
        if start == nil { snapshot.phaseIndex = (doneAt.map { t - $0 < 2 } ?? false) ? 3 : 0 }
        else { snapshot.phaseIndex = active ? 1 : 2 }
        return finished
    }

    /// 10th–90th percentile spread of a path, so single-frame jitter doesn't count as movement.
    static func travel(_ pts: [CGPoint]) -> Double {
        guard pts.count > 2 else { return 0 }
        func spread(_ v: [Double]) -> Double {
            let s = v.sorted()
            return s[Int(Double(s.count - 1) * 0.9)] - s[Int(Double(s.count - 1) * 0.1)]
        }
        let x = spread(pts.map { Double($0.x) }), y = spread(pts.map { Double($0.y) })
        return (x * x + y * y).squareRoot()
    }

    func reset() {
        attempts = []; buf = []; lastAngle = nil; lastT = nil; omega = 0; start = nil; doneAt = nil; snapshot = AnalyzerSnapshot()
    }
}

// MARK: - Pour

/// Measures bottle tilt from the hand's orientation against its resting angle, times the pour
/// and converts it to millilitres using the calibrated flow rate of the user's pourer.
final class PourAnalyzer: TechniqueAnalyzer {
    let spec: TechniqueSpec
    var flowMlPerSec: Double
    private(set) var snapshot = AnalyzerSnapshot()
    private(set) var attempts: [AttemptResult] = []

    var tipAngle = 20.0, pourAngle = 50.0, minPour = 0.2
    private enum State { case idle, tipping(since: Double), pouring, cutting(since: Double) }
    private var state: State = .idle
    private var restAngle: Double?
    private var recentAngles: [(t: Double, a: Double)] = []
    private var pourStartT = 0.0, pourAccum = 0.0, lastT: Double?
    private var startSnap = 0.0
    private var wristPath: [CGPoint] = []
    private var doneAt: Double?

    init(spec: TechniqueSpec, flowMlPerSec: Double) {
        self.spec = spec
        self.flowMlPerSec = flowMlPerSec
    }

    func process(_ f: Frame) -> AttemptResult? {
        let scale = f.cmPerUnit
        var angle: Double?
        var wrist: CGPoint?
        var aspect: CGFloat = 1
        if let h = f.hand, let w = h.p(.wrist), let m = h.p(.middleMCP) ?? h.p(.indexMCP) {
            angle = Geometry.heading(w, m); wrist = w; aspect = h.aspect
        } else if let b = f.body, let arm = f.workingArm, let e = b.p(arm.elbow), let w = b.p(arm.wrist) {
            angle = Geometry.heading(e, w); wrist = w; aspect = b.aspect
        }
        guard let a = angle, let w = wrist else { return nil }
        let t = f.t
        snapshot.trackedPoint = CGPoint(x: w.x / aspect, y: w.y)
        let dt = lastT.map { t - $0 } ?? 0
        lastT = t
        recentAngles.append((t, a))
        recentAngles.removeAll { t - $0.t > 0.5 }

        // Learn the resting hand angle while the hand is still and not pouring.
        if case .idle = state {
            let spread = recentAngles.map { Geometry.headingDelta($0.a, a) }.max() ?? 0
            if restAngle == nil { restAngle = a }
            else if spread < 6, let r = restAngle, Geometry.headingDelta(a, r) < tipAngle {
                restAngle = r + 0.2 * Self.signedDelta(a, r)
            }
        }
        let tilt = Geometry.headingDelta(a, restAngle ?? a)
        snapshot.chartValue = tilt
        snapshot.live[.tilt] = tilt

        var finished: AttemptResult?
        switch state {
        case .idle:
            if tilt >= tipAngle { state = .tipping(since: t) }
        case let .tipping(since):
            if tilt >= pourAngle {
                state = .pouring
                startSnap = t - since
                pourStartT = t
                pourAccum = 0
                wristPath = []
                doneAt = nil
            } else if tilt < tipAngle || t - since > 2.5 { state = .idle }
        case .pouring:
            pourAccum += dt
            wristPath.append(cm(w, scale))
            if tilt < pourAngle { state = .cutting(since: t) }
        case let .cutting(since):
            if tilt >= pourAngle { state = .pouring; pourAccum += dt }
            else if tilt < tipAngle {
                state = .idle
                if pourAccum >= minPour { finished = finish(cut: t - since, t: t) }
            } else if t - since > 2.5 {
                state = .idle
                if pourAccum >= minPour { finished = finish(cut: t - since, t: t) }
            }
        }

        let ml = pourAccum * flowMlPerSec
        switch state {
        case .idle: snapshot.phaseIndex = (doneAt.map { t - $0 < 2 } ?? false) ? 3 : 0
        case .tipping: snapshot.phaseIndex = 1
        case .pouring: snapshot.phaseIndex = 2
        case .cutting: snapshot.phaseIndex = 3
        }
        if case .idle = state, finished == nil, doneAt == nil { snapshot.live[.pourMl] = 0 }
        else if finished == nil { snapshot.live[.pourMl] = ml }
        snapshot.live[.pourTime] = pourAccum
        snapshot.live[.pourError] = (ml - spec.targetMl) / spec.targetMl * 100
        snapshot.active = { if case .idle = state { return false }; return true }()
        return finished
    }

    private func finish(cut: Double, t: Double) -> AttemptResult {
        let ml = pourAccum * flowMlPerSec
        let err = (ml - spec.targetMl) / spec.targetMl * 100
        let sx = Stat.std(wristPath.map { Double($0.x) }), sy = Stat.std(wristPath.map { Double($0.y) })
        let values: [Metric: Double] = [
            .pourMl: ml, .pourTime: pourAccum, .pourError: err, .pourErrorAbs: abs(err),
            .startSnap: startSnap, .cutSnap: cut, .handSteadiness: (sx * sx + sy * sy).squareRoot(),
        ]
        let (score, checks) = Scorer.score(spec, values: values)
        let r = AttemptResult(index: attempts.count + 1, kind: .pour, score: score, checks: checks, values: values, duration: pourAccum, endTime: t)
        attempts.append(r)
        doneAt = t
        snapshot.live[.pourMl] = ml
        return r
    }

    private static func signedDelta(_ a: Double, _ b: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }

    func reset() {
        attempts = []; state = .idle; restAngle = nil; recentAngles = []; pourAccum = 0; lastT = nil; doneAt = nil
        snapshot = AnalyzerSnapshot()
    }
}
