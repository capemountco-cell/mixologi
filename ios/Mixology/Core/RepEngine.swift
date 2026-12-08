import Foundation

struct CheckResult: Identifiable, Hashable, Codable {
    var id: String
    var label: String
    var value: Double
    var credit: Double
    var passed: Bool { credit >= 0.999 }
}

struct RepResult: Identifiable, Hashable {
    var id: Int { index }
    var index: Int
    var score: Int
    var checks: [CheckResult]
    var duration: Double
    var peakSpeed: Double
    var avgSpeed: Double
    /// Extreme signal value reached (e.g. lowest knee angle, highest bar).
    var extreme: Double
    var endTime: TimeInterval

    /// The failed check that cost the most points.
    func worstFault(in spec: ExerciseSpec) -> CheckSpec? {
        let failed = checks.filter { !$0.passed }
        guard !failed.isEmpty else { return nil }
        let byId = Dictionary(uniqueKeysWithValues: spec.checks.map { ($0.id, $0) })
        return failed
            .compactMap { r in byId[r.id].map { ($0, (1 - r.credit) * $0.weight) } }
            .max { $0.1 < $1.1 }?.0
    }
}

/// Live state for the HUD.
struct EngineSnapshot {
    var phaseIndex = 0
    var progress = 0.0
    var speed = 0.0
    var signal: Double?
    var liveChecks: [String: CheckResult] = [:]
}

/// Turns a stream of frame metrics into counted, scored reps.
/// Progress runs 0 (rest) → 1 (full range). A rep starts when progress passes `startAt`,
/// counts once it has reached `minDepth`, and completes when it falls back under `endAt`.
final class RepEngine {
    let spec: ExerciseSpec
    let heightCm: Double
    var startAt = 0.25
    var peakAt = 0.8
    var endAt = 0.15
    var minDepth = 0.5
    var minRepDuration = 0.5
    var preRepWindow = 1.5

    private(set) var reps: [RepResult] = []
    private(set) var snapshot = EngineSnapshot()

    private struct Sample { var t: TimeInterval; var m: [Metric: Double]; var progress: Double; var height: Double? }
    private var active = false
    private var repStart: TimeInterval = 0
    private var peakTime: TimeInterval = 0
    private var maxProgress = 0.0
    private var peakSample: Sample?
    private var window: [Sample] = []
    private var restBuffer: [Sample] = []
    private var lastSample: Sample?
    private var speeds: [Double] = []
    private var smoothedSpeed = 0.0

    init(spec: ExerciseSpec, heightCm: Double) {
        self.spec = spec
        self.heightCm = heightCm
    }

    func progress(for value: Double) -> Double {
        let rest = spec.rest(heightCm: heightCm), peak = spec.peak(heightCm: heightCm)
        guard abs(peak - rest) > 1e-6 else { return 0 }
        return max(0, min(1.2, (value - rest) / (peak - rest)))
    }

    /// Feed one frame. Returns a rep when one completes on this frame.
    @discardableResult
    func process(_ frame: FrameMetrics, at t: TimeInterval) -> RepResult? {
        guard let value = frame[spec.signal] else { return nil }
        let p = progress(for: value)
        let sample = Sample(t: t, m: frame.values, progress: p, height: frame.trackedHeightCm)

        // Speed of the tracked joint (m/s), lightly smoothed.
        if let last = lastSample, let h0 = last.height, let h1 = sample.height, t > last.t {
            let v = (h1 - h0) / 100 / (t - last.t)
            smoothedSpeed += 0.35 * (v - smoothedSpeed)
        }
        let rising = lastSample.map { p >= $0.progress } ?? true
        lastSample = sample
        snapshot.signal = value
        snapshot.progress = p
        snapshot.speed = smoothedSpeed

        var completed: RepResult?
        if !active {
            restBuffer.append(sample)
            restBuffer.removeAll { t - $0.t > preRepWindow }
            if p >= startAt {
                active = true
                repStart = t
                maxProgress = p
                peakSample = sample
                peakTime = t
                window = restBuffer
                speeds = []
            }
        }
        if active {
            window.append(sample)
            speeds.append(abs(smoothedSpeed))
            if p > maxProgress { maxProgress = p; peakSample = sample; peakTime = t }
            if p < endAt {
                active = false
                let duration = t - repStart
                if maxProgress >= minDepth && duration >= minRepDuration {
                    completed = finishRep(endTime: t, duration: duration)
                }
                restBuffer = [sample]
                window = []
            }
        }

        // Phase for the HUD.
        if !active { snapshot.phaseIndex = 0 }
        else if p >= peakAt { snapshot.phaseIndex = 2 }
        else if rising && maxProgress < peakAt { snapshot.phaseIndex = 1 }
        else { snapshot.phaseIndex = 3 }

        // Checks that can already be judged mid-rep, shown live in the list.
        if active { snapshot.liveChecks = evaluate(window: window, peak: peakSample, timing: [:], partial: true) }
        else if completed == nil && reps.isEmpty { snapshot.liveChecks = [:] }
        return completed
    }

    private func finishRep(endTime: TimeInterval, duration: Double) -> RepResult {
        let timing: [Metric: Double] = [
            .repTime: duration,
            .riseTime: peakTime - repStart,
            .lowerTime: endTime - peakTime,
        ]
        let results = evaluate(window: window, peak: peakSample, timing: timing, partial: false)
        let ordered = spec.checks.compactMap { results[$0.id] }
        let totalWeight = spec.checks.reduce(0) { $0 + (results[$1.id] != nil ? $1.weight : 0) }
        let earned = spec.checks.reduce(0.0) { acc, c in acc + (results[c.id]?.credit ?? 0) * (results[c.id] != nil ? c.weight : 0) }
        // Missing range of motion always costs points, even if a check could not be measured.
        let romPenalty = maxProgress >= peakAt ? 1.0 : max(0.5, maxProgress / peakAt)
        let score = totalWeight > 0 ? Int((earned / totalWeight * 100 * romPenalty).rounded()) : Int((romPenalty * 100).rounded())
        let signalValues = window.compactMap { $0.m[spec.signal] }
        let increasing = spec.peak(heightCm: heightCm) > spec.rest(heightCm: heightCm)
        let extreme = (increasing ? signalValues.max() : signalValues.min()) ?? 0
        let rep = RepResult(
            index: reps.count + 1,
            score: max(0, min(100, score)),
            checks: ordered,
            duration: duration,
            peakSpeed: speeds.max() ?? 0,
            avgSpeed: speeds.isEmpty ? 0 : speeds.reduce(0, +) / Double(speeds.count),
            extreme: extreme,
            endTime: endTime)
        reps.append(rep)
        snapshot.liveChecks = Dictionary(uniqueKeysWithValues: ordered.map { ($0.id, $0) })
        return rep
    }

    private func evaluate(window: [Sample], peak: Sample?, timing: [Metric: Double], partial: Bool) -> [String: CheckResult] {
        var out: [String: CheckResult] = [:]
        for c in spec.checks {
            var v: Double?
            switch c.aggregate {
            case .min: v = window.compactMap { $0.m[c.metric] }.min()
            case .max: v = window.compactMap { $0.m[c.metric] }.max()
            case .atPeak: v = partial && maxProgress < peakAt ? nil : peak?.m[c.metric]
            case .atStart:
                // The most "at rest" moment just before the rep (e.g. standing tall, bar in the rack).
                let pre = window.filter { $0.t <= repStart && $0.m[c.metric] != nil }
                let rest = pre.min { $0.progress < $1.progress } ?? window.first { $0.m[c.metric] != nil }
                v = rest?.m[c.metric]
            case .rep: v = timing[c.metric]
            }
            // Mid-rep, a min/max check is only final once the extreme has passed.
            if partial && (c.aggregate == .min || c.aggregate == .max) && maxProgress < peakAt { v = nil }
            if let v { out[c.id] = CheckResult(id: c.id, label: c.label, value: v, credit: c.credit(for: v)) }
        }
        return out
    }

    func reset() {
        reps = []
        snapshot = EngineSnapshot()
        active = false
        window = []
        restBuffer = []
        lastSample = nil
        smoothedSpeed = 0
    }
}
