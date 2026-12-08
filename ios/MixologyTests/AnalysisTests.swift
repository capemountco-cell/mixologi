import XCTest
import CoreGraphics
@testable import Mixology

final class GeometryTests: XCTestCase {
    func testRightAngle() {
        XCTAssertEqual(Geometry.angle(CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)), 90, accuracy: 0.001)
    }

    func testStraightLine() {
        XCTAssertEqual(Geometry.angle(CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 2)), 180, accuracy: 0.001)
    }

    func testDegenerateAngleIsZero() {
        XCTAssertEqual(Geometry.angle(.zero, .zero, CGPoint(x: 1, y: 0)), 0)
    }

    func testVerticalAngles() {
        // Shoulder directly above hip = 0° lean (y grows downward).
        XCTAssertEqual(Geometry.fromVerticalUp(CGPoint(x: 0.5, y: 0.6), CGPoint(x: 0.5, y: 0.3)), 0, accuracy: 0.001)
        XCTAssertEqual(Geometry.fromVerticalUp(CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0)), 45, accuracy: 0.001)
        XCTAssertEqual(Geometry.fromVerticalDown(CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 1)), 0, accuracy: 0.001)
    }
}

/// Builds side-view poses with a given knee angle, for a 1:1 frame.
enum PoseFactory {
    static func standing(kneeAngle: Double = 178, torsoLean: Double = 2, wristAboveShoulder: CGFloat = 0, side: BodySide = .left) -> Pose {
        let ankle = CGPoint(x: 0.5, y: 0.9)
        let shin: CGFloat = 0.2, thigh: CGFloat = 0.2, torso: CGFloat = 0.25
        // Shin leans forward; thigh closes the knee angle backwards.
        let shinDir = 12.0 * .pi / 180
        let knee = CGPoint(x: ankle.x + shin * CGFloat(sin(shinDir)), y: ankle.y - shin * CGFloat(cos(shinDir)))
        let thighDir = shinDir - (180 - kneeAngle) * .pi / 180
        let hip = CGPoint(x: knee.x + thigh * CGFloat(sin(thighDir)), y: knee.y - thigh * CGFloat(cos(thighDir)))
        let lean = torsoLean * .pi / 180
        let shoulder = CGPoint(x: hip.x + torso * CGFloat(sin(lean)), y: hip.y - torso * CGFloat(cos(lean)))
        let wrist = CGPoint(x: shoulder.x + 0.02, y: shoulder.y - wristAboveShoulder)
        let elbow = CGPoint(x: shoulder.x + 0.03, y: (shoulder.y + wrist.y) / 2 + 0.04)
        let nose = CGPoint(x: shoulder.x + 0.04, y: shoulder.y - 0.08)
        let pts: [Joint: CGPoint] = side == .left
            ? [.leftAnkle: ankle, .leftKnee: knee, .leftHip: hip, .leftShoulder: shoulder, .leftWrist: wrist, .leftElbow: elbow, .nose: nose]
            : [.rightAnkle: ankle, .rightKnee: knee, .rightHip: hip, .rightShoulder: shoulder, .rightWrist: wrist, .rightElbow: elbow, .nose: nose]
        return Pose(points: pts, aspect: 1)
    }
}

final class MetricsTests: XCTestCase {
    func testKneeAngleAndScale() {
        let pose = PoseFactory.standing(kneeAngle: 120)
        let m = MetricsCalculator.compute(pose, heightCm: 180, speedJoint: .hip)
        XCTAssertEqual(m[.knee] ?? 0, 120, accuracy: 0.5)
        // Segments sum to 0.65 units → 0.78 * 180 cm.
        XCTAssertEqual(m.cmPerUnit, 0.78 * 180 / 0.65, accuracy: 0.5)
        XCTAssertTrue(pose.fullBodyVisible)
    }

    func testTorsoLean() {
        let m = MetricsCalculator.compute(PoseFactory.standing(torsoLean: 30), heightCm: 175, speedJoint: .hip)
        XCTAssertEqual(m[.torsoLean] ?? 0, 30, accuracy: 0.5)
    }

    func testBarAboveShoulderInCm() {
        let pose = PoseFactory.standing(wristAboveShoulder: 0.2)
        let m = MetricsCalculator.compute(pose, heightCm: 180, speedJoint: .wrist)
        XCTAssertEqual(m[.barVsShoulder] ?? 0, 0.2 * m.cmPerUnit, accuracy: 0.5)
        XCTAssertGreaterThan(m[.barVsShoulder] ?? 0, 40)
    }

    func testDominantSidePicksMoreConfidentSide() {
        let pose = PoseFactory.standing(side: .right)
        XCTAssertEqual(pose.dominantSide, .right)
    }

    func testMissingAnklesIsNotFullBody() {
        var pose = PoseFactory.standing()
        pose.points[.leftAnkle] = nil
        pose.confidence[.leftAnkle] = nil
        XCTAssertFalse(pose.fullBodyVisible)
    }

    func testSmootherConverges() {
        var s = PoseSmoother(alpha: 0.5)
        let a = Pose(points: [.nose: CGPoint(x: 0, y: 0)], aspect: 1)
        let b = Pose(points: [.nose: CGPoint(x: 1, y: 0)], aspect: 1)
        _ = s.smooth(a)
        let out = s.smooth(b)
        XCTAssertEqual(out.points[.nose]?.x ?? 0, 0.5, accuracy: 0.0001)
    }
}

final class RepEngineTests: XCTestCase {
    /// Feeds a squat: stand → descend to `bottom` → stand, each phase `secs` long, at 30 fps.
    private func squatRep(_ engine: RepEngine, start t0: Double, bottom: Double, lean: Double = 10, secs: Double = 1.0) -> (Double, RepResult?) {
        var t = t0
        var result: RepResult?
        let fps = 30.0
        func feed(_ knee: Double) {
            var f = FrameMetrics()
            f[.knee] = knee
            f[.torsoLean] = lean
            f[.hip] = knee
            f.trackedHeightCm = knee / 2
            if let r = engine.process(f, at: t) { result = r }
            t += 1 / fps
        }
        for _ in 0..<15 { feed(172) }
        let steps = Int(secs * fps)
        for i in 0...steps { feed(172 - (172 - bottom) * Double(i) / Double(steps)) }
        for i in 0...steps { feed(bottom + (172 - bottom) * Double(i) / Double(steps)) }
        for _ in 0..<10 { feed(172) }
        return (t, result)
    }

    func testCountsGoodRepWithFullScore() {
        let e = RepEngine(spec: ExerciseCatalog.squat, heightCm: 175)
        let (_, rep) = squatRep(e, start: 0, bottom: 90)
        XCTAssertEqual(e.reps.count, 1)
        XCTAssertEqual(rep?.score, 100)
        XCTAssertTrue(rep?.checks.allSatisfy(\.passed) ?? false)
        XCTAssertEqual(rep?.extreme ?? 0, 90, accuracy: 0.5)
    }

    func testShallowRepLosesDepthPoints() {
        let e = RepEngine(spec: ExerciseCatalog.squat, heightCm: 175)
        let (_, rep) = squatRep(e, start: 0, bottom: 118)
        XCTAssertEqual(e.reps.count, 1)
        let r = try! XCTUnwrap(rep)
        XCTAssertLessThan(r.score, 80)
        XCTAssertFalse(r.checks.first { $0.id == "depth" }!.passed)
        XCTAssertEqual(r.worstFault(in: ExerciseCatalog.squat)?.id, "depth")
    }

    func testForwardLeanIsFlagged() {
        let e = RepEngine(spec: ExerciseCatalog.squat, heightCm: 175)
        let (_, rep) = squatRep(e, start: 0, bottom: 90, lean: 60)
        XCTAssertFalse(rep!.checks.first { $0.id == "torso" }!.passed)
    }

    func testFastDescentFailsTempo() {
        let e = RepEngine(spec: ExerciseCatalog.squat, heightCm: 175)
        let (_, rep) = squatRep(e, start: 0, bottom: 90, secs: 0.4)
        XCTAssertFalse(rep!.checks.first { $0.id == "tempo" }!.passed)
    }

    func testTinyWiggleIsNotARep() {
        let e = RepEngine(spec: ExerciseCatalog.squat, heightCm: 175)
        _ = squatRep(e, start: 0, bottom: 150)
        XCTAssertEqual(e.reps.count, 0)
    }

    func testCountsMultipleReps() {
        let e = RepEngine(spec: ExerciseCatalog.squat, heightCm: 175)
        var t = 0.0
        for _ in 0..<5 { t = squatRep(e, start: t, bottom: 92).0 }
        XCTAssertEqual(e.reps.map(\.index), [1, 2, 3, 4, 5])
    }

    func testPhasesProgress() {
        let e = RepEngine(spec: ExerciseCatalog.squat, heightCm: 175)
        var f = FrameMetrics()
        f[.knee] = 170; e.process(f, at: 0)
        XCTAssertEqual(e.snapshot.phaseIndex, 0)
        f[.knee] = 140; e.process(f, at: 0.3)
        XCTAssertEqual(e.snapshot.phaseIndex, 1)
        f[.knee] = 95; e.process(f, at: 0.8)
        XCTAssertEqual(e.snapshot.phaseIndex, 2)
        f[.knee] = 130; e.process(f, at: 1.2)
        XCTAssertEqual(e.snapshot.phaseIndex, 3)
    }

    func testPushPressHeightScaledSignal() {
        let spec = ExerciseCatalog.pushPress
        let e = RepEngine(spec: spec, heightCm: 180)
        XCTAssertEqual(e.progress(for: 0.03 * 180), 0, accuracy: 0.0001)
        XCTAssertEqual(e.progress(for: 0.27 * 180), 1, accuracy: 0.0001)
    }

    func testCheckCreditFallsOffWithTolerance() {
        let c = CheckSpec(id: "x", label: "x", metric: .knee, aggregate: .min, upper: 100, tolerance: 20, cue: "")
        XCTAssertEqual(c.credit(for: 95), 1)
        XCTAssertEqual(c.credit(for: 110), 0.5, accuracy: 0.0001)
        XCTAssertEqual(c.credit(for: 130), 0)
        XCTAssertEqual(c.targetText, "≤ 100°")
    }

    func testAllExercisesAreWellFormed() {
        XCTAssertEqual(Set(ExerciseCatalog.all.map(\.id)).count, ExerciseCatalog.all.count)
        for ex in ExerciseCatalog.all {
            XCTAssertEqual(ex.phases.count, 4, ex.id)
            XCTAssertFalse(ex.checks.isEmpty, ex.id)
            XCTAssertNotEqual(ex.restValue, ex.peakValue, ex.id)
            XCTAssertEqual(Set(ex.checks.map(\.id)).count, ex.checks.count, ex.id)
        }
    }
}
