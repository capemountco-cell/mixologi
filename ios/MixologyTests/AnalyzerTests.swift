import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import Mixology

/// Synthetic camera frames: shoulders 0.2 units apart (so cmPerUnit = 200 → 1 unit = 200 cm).
enum FrameFactory {
    static let scale = 200.0

    static func body(left wristL: CGPoint?, right wristR: CGPoint?, elbowR: CGPoint = CGPoint(x: 0.62, y: 0.55)) -> Pose {
        var pts: [Joint: CGPoint] = [
            .leftShoulder: CGPoint(x: 0.6, y: 0.4), .rightShoulder: CGPoint(x: 0.4, y: 0.4),
            // The "left"-labelled arm is on screen-right: the working arm for a right-hander in a mirrored frame.
            .leftElbow: elbowR, .rightElbow: CGPoint(x: 0.38, y: 0.55), .nose: CGPoint(x: 0.5, y: 0.3),
        ]
        if let wristL { pts[.leftWrist] = wristL }
        if let wristR { pts[.rightWrist] = wristR }
        return Pose(points: pts, aspect: 1)
    }

    static func frame(t: Double, body: Pose?, hand: HandPose? = nil) -> Frame {
        Frame(t: t, body: body, hand: hand, cmPerUnit: scale, workingOnScreenRight: true)
    }
}

final class GeometryTests: XCTestCase {
    func testAngles() {
        XCTAssertEqual(Geometry.angle(CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)), 90, accuracy: 0.001)
        XCTAssertEqual(Geometry.heading(.zero, CGPoint(x: 0, y: 1)), 90, accuracy: 0.001)
        XCTAssertEqual(Geometry.headingDelta(170, -170), 20, accuracy: 0.001)
    }

    func testScaleFromShoulders() {
        let pose = FrameFactory.body(left: nil, right: CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(Scale.cmPerUnit(pose, heightCm: 174) ?? 0, 174 * 0.23 / 0.2, accuracy: 0.01)
    }

    func testWorkingArmPickedByScreenSide() {
        let pose = FrameFactory.body(left: CGPoint(x: 0.65, y: 0.6), right: CGPoint(x: 0.35, y: 0.6))
        // "left" labelled shoulder sits on screen right in this mirrored frame.
        XCTAssertEqual(pose.arm(onScreenRight: true).wrist, .leftWrist)
        XCTAssertEqual(pose.arm(onScreenRight: false).wrist, .rightWrist)
    }

    func testStats() {
        XCTAssertEqual(Stat.mean([1, 2, 3]), 2)
        XCTAssertEqual(Stat.median([5, 1, 3, 2]), 2.5)
        XCTAssertEqual(Stat.cv([10, 10, 10]), 0)
    }
}

final class ShakeAnalyzerTests: XCTestCase {
    /// Both hands on the tin, oscillating diagonally at `hz` with `throwCm` peak-to-peak.
    private func run(_ a: ShakeAnalyzer, seconds: Double, hz: Double, throwCm: Double, apart: Bool = false, startAt: Double = 0) -> [AttemptResult] {
        var out: [AttemptResult] = []
        let fps = 30.0
        let amp = throwCm / 2 / FrameFactory.scale
        var t = startAt
        let center = CGPoint(x: 0.5, y: 0.36) // a little above the shoulder line
        func push(_ offset: Double) {
            let c = CGPoint(x: center.x + offset * 0.6, y: center.y - offset * 0.8)
            let l = CGPoint(x: c.x + (apart ? 0.25 : 0.03), y: c.y), r = CGPoint(x: c.x - 0.03, y: c.y)
            if let res = a.process(FrameFactory.frame(t: t, body: FrameFactory.body(left: l, right: r))) { out.append(res) }
            t += 1 / fps
        }
        for _ in 0..<20 { push(0) }
        for i in 0..<Int(seconds * fps) { push(amp * sin(2 * .pi * hz * Double(i) / fps)) }
        for _ in 0..<80 { push(0) }
        return out
    }

    func testGoodShakeScoresHigh() {
        let a = ShakeAnalyzer(spec: TechniqueCatalog.shake)
        let res = run(a, seconds: 12, hz: 3, throwCm: 22)
        XCTAssertEqual(res.count, 1)
        let r = try! XCTUnwrap(res.first)
        XCTAssertEqual(r.values[.shakeRate] ?? 0, 3, accuracy: 0.25)
        XCTAssertEqual(r.values[.shakeTime] ?? 0, 12, accuracy: 1.0)
        XCTAssertEqual(r.values[.throwLength] ?? 0, 22, accuracy: 3)
        XCTAssertEqual(r.values[.handsOnTin] ?? 0, 100, accuracy: 0.1)
        XCTAssertGreaterThanOrEqual(r.score, 95)
    }

    func testShortLazyShakeIsFlagged() {
        let a = ShakeAnalyzer(spec: TechniqueCatalog.shake)
        let r = try! XCTUnwrap(run(a, seconds: 5, hz: 1.6, throwCm: 10).first)
        XCTAssertLessThan(r.score, 60)
        XCTAssertEqual(r.worstFault(in: TechniqueCatalog.shake)?.id, "time")
        XCTAssertFalse(r.checks.first { $0.id == "rate" }!.passed)
    }

    func testOneHandShakeFailsHandsCheck() {
        let a = ShakeAnalyzer(spec: TechniqueCatalog.shake)
        let r = try! XCTUnwrap(run(a, seconds: 12, hz: 3, throwCm: 22, apart: true).first)
        XCTAssertFalse(r.checks.first { $0.id == "hands" }!.passed)
    }

    func testStillHandsAreNotAnAttempt() {
        let a = ShakeAnalyzer(spec: TechniqueCatalog.shake)
        XCTAssertTrue(run(a, seconds: 6, hz: 3, throwCm: 1).isEmpty)
    }

    func testRecipeTargetsChangeTheTimeCheck() {
        let spec = TechniqueCatalog.shake.with(TechniqueTargets(seconds: 6...10, dryShake: true))
        XCTAssertEqual(spec.name, "Dry Shake")
        let a = ShakeAnalyzer(spec: spec)
        let r = try! XCTUnwrap(run(a, seconds: 8, hz: 3, throwCm: 22).first)
        XCTAssertTrue(r.checks.first { $0.id == "time" }!.passed)
    }
}

final class StirAnalyzerTests: XCTestCase {
    private func hand(_ tip: CGPoint) -> HandPose { HandPose(points: [.indexTip: tip, .wrist: CGPoint(x: tip.x, y: tip.y + 0.05)], aspect: 1) }

    private func run(_ a: StirAnalyzer, seconds: Double, rps: Double, radiusCm: Double, elbowWobbleCm: Double = 0) -> [AttemptResult] {
        var out: [AttemptResult] = []
        let fps = 30.0
        let r = radiusCm / FrameFactory.scale
        var t = 0.0
        let c = CGPoint(x: 0.45, y: 0.6)
        func push(_ p: CGPoint, _ i: Int) {
            let wob = elbowWobbleCm / FrameFactory.scale * sin(Double(i) * 0.3)
            let body = FrameFactory.body(left: CGPoint(x: 0.6, y: 0.65), right: p, elbowR: CGPoint(x: 0.62 + wob, y: 0.55))
            if let res = a.process(FrameFactory.frame(t: t, body: body, hand: hand(p))) { out.append(res) }
            t += 1 / fps
        }
        for i in 0..<20 { push(c, i) }
        for i in 0..<Int(seconds * fps) {
            let th = 2 * .pi * rps * Double(i) / fps
            push(CGPoint(x: c.x + r * cos(th), y: c.y + r * sin(th)), i)
        }
        for i in 0..<75 { push(c, i) }
        return out
    }

    func testSmoothStir() {
        let a = StirAnalyzer(spec: TechniqueCatalog.stir)
        let res = run(a, seconds: 25, rps: 2, radiusCm: 3)
        XCTAssertEqual(res.count, 1)
        let r = try! XCTUnwrap(res.first)
        XCTAssertEqual(r.values[.stirRate] ?? 0, 2, accuracy: 0.2)
        XCTAssertEqual(r.values[.stirTime] ?? 0, 25, accuracy: 1.5)
        XCTAssertLessThan(r.values[.elbowTravel] ?? 99, 2)
        XCTAssertGreaterThanOrEqual(r.score, 90)
    }

    func testArmyStirIsFlagged() {
        let a = StirAnalyzer(spec: TechniqueCatalog.stir)
        let r = try! XCTUnwrap(run(a, seconds: 25, rps: 2, radiusCm: 3, elbowWobbleCm: 12).first)
        XCTAssertFalse(r.checks.first { $0.id == "arm" }!.passed)
    }

    func testShortStirFailsTime() {
        let a = StirAnalyzer(spec: TechniqueCatalog.stir)
        let r = try! XCTUnwrap(run(a, seconds: 8, rps: 2, radiusCm: 3).first)
        XCTAssertEqual(r.worstFault(in: TechniqueCatalog.stir)?.id, "time")
    }
}

final class PourAnalyzerTests: XCTestCase {
    /// Hand rotates from resting to `peak` degrees, holds for `holdSeconds`, and snaps back.
    private func run(_ a: PourAnalyzer, holdSeconds: Double, peak: Double = 100, rampSeconds: Double = 0.15) -> [AttemptResult] {
        var out: [AttemptResult] = []
        let fps = 60.0
        var t = 0.0
        let w = CGPoint(x: 0.5, y: 0.6)
        func push(_ deg: Double) {
            let rad = (-90 + deg) * .pi / 180 // resting: knuckles straight up from the wrist
            let m = CGPoint(x: w.x + 0.04 * cos(rad), y: w.y + 0.04 * sin(rad))
            let hand = HandPose(points: [.wrist: w, .middleMCP: m], aspect: 1)
            if let r = a.process(FrameFactory.frame(t: t, body: FrameFactory.body(left: nil, right: w), hand: hand)) { out.append(r) }
            t += 1 / fps
        }
        for _ in 0..<60 { push(0) }
        let ramp = Int(rampSeconds * fps)
        for i in 0..<ramp { push(peak * Double(i) / Double(ramp)) }
        for _ in 0..<Int(holdSeconds * fps) { push(peak) }
        for i in 0..<ramp { push(peak * (1 - Double(i) / Double(ramp))) }
        for _ in 0..<30 { push(0) }
        return out
    }

    func testAccuratePour() {
        let spec = TechniqueCatalog.pour.with(TechniqueTargets(ml: 30))
        let a = PourAnalyzer(spec: spec, flowMlPerSec: 25)
        let res = run(a, holdSeconds: 1.2)
        XCTAssertEqual(res.count, 1)
        let r = try! XCTUnwrap(res.first)
        XCTAssertEqual(r.values[.pourMl] ?? 0, 30 + 25 * 0.1, accuracy: 3) // hold + the part of each ramp above 50°
        XCTAssertLessThan(r.values[.startSnap] ?? 9, 0.35)
        XCTAssertLessThan(r.values[.cutSnap] ?? 9, 0.3)
        XCTAssertGreaterThanOrEqual(r.score, 90)
    }

    func testOverPourNamesTheNumber() {
        let spec = TechniqueCatalog.pour.with(TechniqueTargets(ml: 30))
        let a = PourAnalyzer(spec: spec, flowMlPerSec: 25)
        let r = try! XCTUnwrap(run(a, holdSeconds: 2.0).first)
        XCTAssertGreaterThan(r.values[.pourError] ?? 0, 50)
        let fault = try! XCTUnwrap(r.worstFault(in: spec))
        XCTAssertEqual(fault.id, "accuracy")
        let line = CoachEngine.correction(for: fault, in: r, spec: spec)
        XCTAssertTrue(line.contains("aim for 30"), line)
        XCTAssertTrue(line.contains("sooner"), line)
    }

    func testHesitantTipIsFlagged() {
        let a = PourAnalyzer(spec: TechniqueCatalog.pour, flowMlPerSec: 25)
        let r = try! XCTUnwrap(run(a, holdSeconds: 1.0, rampSeconds: 2.0).first)
        XCTAssertFalse(r.checks.first { $0.id == "start" }!.passed)
        XCTAssertFalse(r.checks.first { $0.id == "cut" }!.passed)
    }

    func testSmallWristTurnIsNotAPour() {
        let a = PourAnalyzer(spec: TechniqueCatalog.pour, flowMlPerSec: 25)
        XCTAssertTrue(run(a, holdSeconds: 1.0, peak: 30).isEmpty)
    }
}

final class RecipeTests: XCTestCase {
    func testClassicsAreWellFormed() {
        XCTAssertEqual(Set(RecipeBook.classics.map(\.id)).count, RecipeBook.classics.count)
        for r in RecipeBook.classics {
            XCTAssertGreaterThanOrEqual(r.measuredSteps, 1, r.name) // the shake or stir
            for s in r.steps where s.kind == .pour {
                XCTAssertGreaterThan(s.oz, 0, r.name)
                XCTAssertFalse(s.measured, "pours are jiggered, not camera-measured")
                XCTAssertTrue(s.shortLabel.contains(" oz "), s.shortLabel)
            }
        }
    }

    func testStepTargets() {
        let pour = RecipeStep(kind: .pour, ingredient: "gin", ml: Oz.ml(1.5))
        XCTAssertNil(pour.technique)
        XCTAssertFalse(pour.measured)
        XCTAssertEqual(pour.instruction, "Jigger 1.5 oz of gin.")
        XCTAssertEqual(RecipeStep(kind: .pour, ingredient: "gin", ml: 45, display: "1.5 oz Gin").instruction, "Jigger 1.5 oz Gin.")
        let shake = RecipeStep(kind: .shake, seconds: 12)
        let time = shake.technique!.checks.first { $0.id == "time" }!
        XCTAssertTrue(time.lower <= 12 && time.upper >= 12)
        XCTAssertEqual(RecipeStep(kind: .action, text: "Strain").instruction, "Strain.")
    }

    func testParsesAIRecipeAndDropsJunk() {
        let json: [String: Any] = [
            "name": "Paloma", "style": "Highball", "glass": "Highball", "garnish": "Grapefruit",
            "steps": [
                ["kind": "pour", "ingredient": "tequila", "oz": 2],
                ["kind": "pour", "ingredient": "lime", "ml": 22.0], // older replies in ml → .75 oz
                ["kind": "pour", "ingredient": "", "oz": 0.5], // no ingredient → dropped
                ["kind": "flambé", "text": "?"], // unknown → dropped
                ["kind": "shake", "seconds": 400], // clamped
                ["kind": "action", "text": "Top with grapefruit soda"],
            ],
        ]
        let r = try! XCTUnwrap(RecipeBook.fromAI(json))
        XCTAssertEqual(r.name, "Paloma")
        XCTAssertEqual(r.steps.count, 4)
        XCTAssertEqual(r.steps[2].seconds, 60)
        XCTAssertEqual(r.steps[0].shortLabel, "2 oz tequila")
        XCTAssertEqual(r.steps[1].shortLabel, ".75 oz lime")
        XCTAssertTrue(r.custom)
        XCTAssertNil(RecipeBook.fromAI(["name": "Nothing", "steps": [["kind": "action", "text": "Wave"]]]))
    }

    func testOunceLabels() {
        XCTAssertEqual(Oz.label(1.5), "1.5 oz")
        XCTAssertEqual(Oz.label(0.75), ".75 oz")
        XCTAssertEqual(Oz.label(2), "2 oz")
        XCTAssertEqual(Oz.label(0.125), ".125 oz")
        XCTAssertEqual(Oz.from(ml: 30), 1)
        XCTAssertEqual(Oz.from(ml: 45), 1.5)
    }

    func testFreePourIsRetired() {
        XCTAssertFalse(TechniqueCatalog.all.contains { $0.kind == .pour })
    }
}

final class HandPickerTests: XCTestCase {
    func testPicksHandNearestWorkingWrist() {
        let body = Pose(points: [.leftShoulder: CGPoint(x: 0.6, y: 0.3), .rightShoulder: CGPoint(x: 0.4, y: 0.3),
                                 .leftWrist: CGPoint(x: 0.7, y: 0.6), .rightWrist: CGPoint(x: 0.3, y: 0.6)])
        let a = HandPose(points: [.wrist: CGPoint(x: 0.31, y: 0.61)], aspect: 1)
        let b = HandPose(points: [.wrist: CGPoint(x: 0.69, y: 0.62)], aspect: 1)
        XCTAssertEqual(HandPicker.pick([a, b], body: body, workingOnScreenRight: true), b)
        XCTAssertEqual(HandPicker.pick([a, b], body: body, workingOnScreenRight: false), a)
    }

    func testFallsBackToScreenSide() {
        let a = HandPose(points: [.wrist: CGPoint(x: 0.2, y: 0.5)], aspect: 1)
        let b = HandPose(points: [.wrist: CGPoint(x: 0.8, y: 0.5)], aspect: 1)
        XCTAssertEqual(HandPicker.pick([a, b], body: nil, workingOnScreenRight: true), b)
        XCTAssertNil(HandPicker.pick([], body: nil, workingOnScreenRight: true))
    }
}
