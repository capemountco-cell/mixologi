import XCTest
@testable import Mixology

final class ShakeSchoolTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func day(_ d: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(d) * 86_400) }

    func testCurriculumHasUniqueIDsInThreeUnits() {
        XCTAssertEqual(ShakeCurriculum.units.count, 3)
        XCTAssertEqual(ShakeCurriculum.all.count, 9)
        XCTAssertEqual(Set(ShakeCurriculum.all.map(\.id)).count, 9)
        for l in ShakeCurriculum.all where l.style != .drill {
            XCTAssertGreaterThan(l.strokes, 0, l.id)
            XCTAssertGreaterThan(l.tempo, 0, l.id)
        }
    }

    func testLessonsUnlockInOrder() {
        var p = ShakeProgress()
        XCTAssertEqual(p.status(of: "f-1"), .current)
        XCTAssertEqual(p.status(of: "f-2"), .locked)
        let r = p.record(ShakeCurriculum.lesson("f-1")!, stars: 2, on: day(0), calendar: cal)
        XCTAssertEqual(r.unlocked, "f-2")
        XCTAssertEqual(p.status(of: "f-1"), .done(2))
        XCTAssertEqual(p.status(of: "f-2"), .current)
    }

    func testZeroStarsRecordsNothing() {
        var p = ShakeProgress()
        let r = p.record(ShakeCurriculum.lesson("f-1")!, stars: 0, on: day(0), calendar: cal)
        XCTAssertEqual(r.xp, 0)
        XCTAssertEqual(p, ShakeProgress())
    }

    func testReplayGivesSmallXPAndBonusForMoreStars() {
        var p = ShakeProgress()
        let l = ShakeCurriculum.lesson("f-1")!
        XCTAssertEqual(p.record(l, stars: 1, on: day(0), calendar: cal).xp, l.xp)
        let again = p.record(l, stars: 3, on: day(0), calendar: cal)
        XCTAssertEqual(again.xp, 5 + 10)
        XCTAssertTrue(again.improved)
        XCTAssertNil(again.unlocked)
        XCTAssertEqual(p.record(l, stars: 2, on: day(0), calendar: cal).bestStars, 3)
    }

    func testStreakAndDailyGoal() {
        var p = ShakeProgress()
        let l = ShakeCurriculum.lesson("f-1")!
        p.record(l, stars: 1, on: day(0), calendar: cal)
        p.record(l, stars: 1, on: day(0), calendar: cal)
        let third = p.record(l, stars: 1, on: day(0), calendar: cal)
        XCTAssertTrue(third.goalMetNow)
        XCTAssertEqual(third.streak, 1)
        XCTAssertEqual(p.record(l, stars: 1, on: day(1), calendar: cal).streak, 2)
        XCTAssertEqual(p.lessonsToday(day(1), calendar: cal), 1)
        XCTAssertEqual(p.liveStreak(day(2), calendar: cal), 2)
        XCTAssertEqual(p.liveStreak(day(3), calendar: cal), 0)
        XCTAssertEqual(p.record(l, stars: 1, on: day(5), calendar: cal).streak, 1)
    }

    func testStarsFromBeats() {
        XCTAssertEqual(StrokeTally(strokes: 12, onBeat: 11, target: 12).stars, 3)
        XCTAssertEqual(StrokeTally(strokes: 12, onBeat: 10, target: 12).stars, 2)
        XCTAssertEqual(StrokeTally(strokes: 12, onBeat: 10, target: 12).nextStarHint, "Hit 11 on the beat for the third star.")
        XCTAssertEqual(StrokeTally(strokes: 12, onBeat: 3, target: 12).stars, 1)
        XCTAssertEqual(StrokeTally(strokes: 4, onBeat: 4, target: 12).stars, 0)
        XCTAssertEqual(StrokeTally(strokes: 12, onBeat: 10, target: 12).percentOnBeat, 83)
    }

    /// Samples a wrist moving up and down sinusoidally at `hz` with amplitude `cm`.
    private func wave(_ t: Double, hz: Double, cm: Double = 12, phase: Double = 0) -> Double {
        cm * sin(2 * .pi * hz * t + phase)
    }

    func testSingleShakeOnTheBeat() {
        let c = StrokeCounter(style: .single, tempo: 2, paced: true, target: 12)
        var t = 0.0
        while t < 10 && !c.finished { c.feed(t: t, left: wave(t, hz: 2), right: wave(t, hz: 2) + 3); t += 1 / 30 }
        XCTAssertTrue(c.finished)
        XCTAssertEqual(c.tally.strokes, 12)
        XCTAssertGreaterThanOrEqual(c.tally.onBeat, 11)
    }

    func testOffTempoShakeIsOffTheBeat() {
        let c = StrokeCounter(style: .single, tempo: 2, paced: true, target: 12)
        var t = 0.0
        while t < 10 && !c.finished { c.feed(t: t, left: wave(t, hz: 3.5), right: nil); t += 1 / 30 }
        XCTAssertTrue(c.finished)
        XCTAssertLessThanOrEqual(c.tally.onBeat, 2)
    }

    func testUnpacedLessonRewardsFastShaking() {
        let c = StrokeCounter(style: .single, tempo: 3, paced: false, target: 12)
        var t = 0.0
        while t < 10 && !c.finished { c.feed(t: t, left: wave(t, hz: 3.3), right: nil); t += 1 / 30 }
        XCTAssertGreaterThanOrEqual(c.tally.onBeat, 11)
    }

    func testStillHandsCountNothing() {
        let c = StrokeCounter(style: .single, tempo: 2, paced: true, target: 12)
        var t = 0.0
        while t < 5 { c.feed(t: t, left: 0.5 * sin(t * 13), right: nil); t += 1 / 30 }
        XCTAssertEqual(c.tally.strokes, 0)
    }

    func testAlternatingTinsCountEachHand() {
        // Each hand at 1 Hz, half a cycle apart: 2 strokes a second in total, alternating hands.
        let c = StrokeCounter(style: .alternating, tempo: 2, paced: true, target: 12)
        var t = 0.0
        while t < 10 && !c.finished { c.feed(t: t, left: wave(t, hz: 1), right: wave(t, hz: 1, phase: .pi)); t += 1 / 30 }
        XCTAssertTrue(c.finished)
        XCTAssertGreaterThanOrEqual(c.tally.onBeat, 10)
        XCTAssertNotEqual(c.events[3].hand, c.events[4].hand)
    }

    func testHandsInSyncAreNotAlternating() {
        let c = StrokeCounter(style: .alternating, tempo: 2, paced: true, target: 12)
        var t = 0.0
        while t < 10 && !c.finished { c.feed(t: t, left: wave(t, hz: 1), right: wave(t, hz: 1)); t += 1 / 30 }
        XCTAssertLessThan(c.tally.onBeat, 7)
    }

    func testMatchedPairCountsBothTinsAsOneStroke() {
        let c = StrokeCounter(style: .matched, tempo: 1.5, paced: true, target: 12)
        var t = 0.0
        while t < 12 && !c.finished { c.feed(t: t, left: wave(t, hz: 1.5), right: wave(t, hz: 1.5, phase: 0.2)); t += 1 / 30 }
        XCTAssertTrue(c.finished)
        XCTAssertTrue(c.events.allSatisfy { $0.hand == .both })
        XCTAssertGreaterThanOrEqual(c.tally.onBeat, 11)
    }

    func testOppositeTinsAreNotMatched() {
        let c = StrokeCounter(style: .matched, tempo: 1.5, paced: true, target: 12)
        var t = 0.0
        while t < 12 && !c.finished { c.feed(t: t, left: wave(t, hz: 1.5), right: wave(t, hz: 1.5, phase: .pi)); t += 1 / 30 }
        XCTAssertLessThanOrEqual(c.tally.onBeat, 1)
    }
}
