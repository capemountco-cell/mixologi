import XCTest
@testable import Mixology

private func attempt(_ i: Int, kind: TechniqueKind = .shake, score: Int, failing: [String] = [], values: [Metric: Double] = [:]) -> AttemptResult {
    let spec = TechniqueCatalog.spec(kind)
    let checks = spec.checks.map { CheckResult(id: $0.id, label: $0.label, value: 0, credit: failing.contains($0.id) ? 0.2 : 1) }
    return AttemptResult(index: i, kind: kind, score: score, checks: checks, values: values, duration: 10, endTime: 0)
}

final class CoachEngineTests: XCTestCase {
    func testPraiseOnCleanAttempt() {
        var c = CoachEngine()
        let (say, _) = c.attemptCompleted(attempt(1, score: 97), spec: TechniqueCatalog.shake, isLast: false, now: 1)
        XCTAssertEqual(say?.text, "97. Beautiful.")
        XCTAssertEqual(say?.key, "praise")
    }

    func testCorrectionUsesMeasuredTime() {
        var c = CoachEngine()
        let a = attempt(1, score: 60, failing: ["time"], values: [.shakeTime: 6])
        let (say, _) = c.attemptCompleted(a, spec: TechniqueCatalog.shake, isLast: false, now: 1)
        XCTAssertEqual(say?.key, "time")
        XCTAssertTrue(say!.text.hasPrefix("Only 6 seconds."), say!.text)
    }

    func testRepeatedFaultIsNotNaggedButPourNumbersAlwaysAre() {
        var c = CoachEngine()
        _ = c.attemptCompleted(attempt(1, score: 70, failing: ["rate"]), spec: TechniqueCatalog.shake, isLast: false, now: 1)
        let (second, _) = c.attemptCompleted(attempt(2, score: 71, failing: ["rate"]), spec: TechniqueCatalog.shake, isLast: false, now: 5)
        XCTAssertEqual(second?.text, "71.")
        XCTAssertEqual(c.streak(for: "rate"), 2)

        var p = CoachEngine()
        let spec = TechniqueCatalog.pour.with(TechniqueTargets(ml: 30))
        let over = attempt(1, kind: .pour, score: 50, failing: ["accuracy"], values: [.pourMl: 38])
        _ = p.attemptCompleted(over, spec: spec, isLast: false, now: 1)
        let (again, _) = p.attemptCompleted(attempt(2, kind: .pour, score: 50, failing: ["accuracy"], values: [.pourMl: 37]), spec: spec, isLast: false, now: 3)
        XCTAssertEqual(again?.text, "37 ml, aim for 30. Cut a touch sooner.")
    }

    func testAsksAIEverySecondAttemptAndAtTheEnd() {
        var c = CoachEngine()
        XCTAssertFalse(c.attemptCompleted(attempt(1, score: 80), spec: TechniqueCatalog.shake, isLast: false, now: 1).askAI)
        XCTAssertTrue(c.attemptCompleted(attempt(2, score: 80), spec: TechniqueCatalog.shake, isLast: false, now: 5).askAI)
        XCTAssertTrue(c.attemptCompleted(attempt(3, score: 80), spec: TechniqueCatalog.shake, isLast: true, now: 9).askAI)
    }

    func testStaleAILineIsDropped() {
        let c = CoachEngine()
        XCTAssertTrue(c.shouldPlayAI(requestedAt: 0, now: 3, isSessionEnd: false))
        XCTAssertFalse(c.shouldPlayAI(requestedAt: 0, now: 9, isSessionEnd: false))
        XCTAssertTrue(c.shouldPlayAI(requestedAt: 0, now: 30, isSessionEnd: true))
    }

    func testAIContextIsValidJSONWithMeasuredValues() {
        let c = CoachEngine(userName: "Sam")
        let a = attempt(1, kind: .pour, score: 70, failing: ["accuracy"], values: [.pourMl: 34, .pourError: 13.3])
        let ctx = c.aiContext(event: "session_end", sessionTitle: "Free Pour", spec: TechniqueCatalog.pour,
                              attempts: [a], recipe: RecipeBook.classics[0], focus: "cut")
        XCTAssertTrue(JSONSerialization.isValidJSONObject(ctx))
        XCTAssertEqual(ctx["name"] as? String, "Sam")
        XCTAssertEqual(ctx["pour_target_ml"] as? Double, 30)
        XCTAssertEqual(ctx["pour_errors_pct"] as? [Double], [13.3])
    }

    func testVoiceSegments() {
        XCTAssertEqual(SpeechText.segments("34 ml, aim for 30. Cut a touch sooner."), ["34 ml, aim for 30.", "Cut a touch sooner."])
    }
}

final class GamificationTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func day(_ d: Int, hour: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))! }

    private func session(_ d: Int, mode: SessionMode = .technique, ref: String = "pour", attempts: [AttemptRecord], completed: Bool = true) -> SessionSnapshot {
        SessionSnapshot(id: UUID(), mode: mode, refID: ref, title: ref, startedAt: day(d), duration: 60, attempts: attempts,
                        targetAttempts: attempts.count, completed: completed, faultCounts: [:])
    }

    private func pour(_ err: Double, score: Int = 90) -> AttemptRecord { AttemptRecord(kind: .pour, score: score, values: ["pourError": err]) }

    func testXP() {
        let s = session(1, attempts: [pour(1, score: 100), pour(3, score: 80)])
        XCTAssertEqual(XP.forSession(s), 10 + 8 + 10 + 20)
        let drink = session(1, mode: .recipe, ref: "daiquiri", attempts: [pour(1, score: 80)])
        XCTAssertEqual(XP.forSession(drink), 8 + 50)
    }

    func testLevelsAndTitles() {
        XCTAssertEqual(XP.level(for: 99), 1)
        XCTAssertEqual(XP.level(for: 100), 2)
        XCTAssertEqual(XP.levelProgress(for: 200), 0.5, accuracy: 0.0001)
        XCTAssertEqual(XP.title(for: 1), "Barback")
        XCTAssertEqual(XP.title(for: 20), "Master Mixologist")
    }

    func testStreak() {
        let s = Stats(sessions: [session(5, attempts: [pour(1)]), session(6, attempts: [pour(1)])], calendar: cal, now: day(7))
        XCTAssertEqual(s.streak, 2)
        XCTAssertEqual(Stats(sessions: [session(4, attempts: [pour(1)])], calendar: cal, now: day(7)).streak, 0)
    }

    func testOldPourHistoryStillReadsButEarnsNoPourBadges() {
        let s = Stats(sessions: [session(1, attempts: [pour(4), pour(-1.5), pour(3), pour(20)])], calendar: cal, now: day(1))
        let ids = Set(s.unlocked.map(\.id))
        XCTAssertFalse(ids.contains("firstPour"))
        XCTAssertFalse(ids.contains("bullseye"))
        XCTAssertFalse(ids.contains("firstDrink"))
        XCTAssertEqual(s.bestPourRun(withinPct: 5), 3)
        XCTAssertFalse(DailyChallenges.pool.contains { if case .accuratePours = $0.kind { return true }; return false })
    }

    func testDrinkAchievementsAndChallenges() {
        let drink = session(2, mode: .recipe, ref: "negroni", attempts: [pour(2), AttemptRecord(kind: .stir, score: 92, values: [:])])
        let s = Stats(sessions: [drink], calendar: cal, now: day(2))
        let ids = Set(s.unlocked.map(\.id))
        XCTAssertTrue(ids.contains("firstDrink"))
        XCTAssertTrue(ids.contains("silkStir"))
        let recipes = Challenge(id: "r", title: "", kind: .recipes, goal: 1, xp: 1)
        XCTAssertEqual(DailyChallenges.progress(recipes, sessions: [drink]), 1)
        let both = Challenge(id: "t", title: "", kind: .techniques, goal: 3, xp: 1)
        XCTAssertEqual(DailyChallenges.progress(both, sessions: [drink]), 2)
        let expected = DailyChallenges.forDay(day(2), calendar: cal)
            .filter { DailyChallenges.progress($0, sessions: [drink]) >= $0.goal }.reduce(0) { $0 + $1.xp }
        XCTAssertEqual(s.challengeXP, expected)
    }

    func testDailyChallengesStableAndDistinct() {
        let a = DailyChallenges.forDay(day(3), calendar: cal), b = DailyChallenges.forDay(day(3, hour: 23), calendar: cal)
        XCTAssertEqual(a.map(\.id), b.map(\.id))
        XCTAssertEqual(Set(a.map(\.id)).count, 3)
    }

    func testAttemptRecordRoundTrip() throws {
        let rec = AttemptRecord(attempt(1, kind: .pour, score: 88, values: [.pourMl: 31.234]))
        XCTAssertEqual(rec.value(.pourMl), 31.23)
        let back = try JSONDecoder().decode(AttemptRecord.self, from: JSONEncoder().encode(rec))
        XCTAssertEqual(back, rec)
    }
}

#if canImport(Security)
final class APITests: XCTestCase {
    func testRequestShapeHasNoSecrets() throws {
        let api = MixologyAPI(deviceID: "test-device-0001")
        let req = try api.makeRequest(action: "speak", body: ["text": "Hi"])
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url, MixologyAPI.endpoint)
        let json = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
        XCTAssertEqual(json["action"] as? String, "speak")
        XCTAssertEqual(json["device_id"] as? String, "test-device-0001")
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"))
    }

    func testDecodesSpeechReply() throws {
        let r = try JSONDecoder().decode(MixologyAPI.SpeechReply.self, from: Data(#"{"text":"Nice","audio_mp3":"SGVsbG8="}"#.utf8))
        XCTAssertEqual(r.audioData, Data("Hello".utf8))
    }
}
#endif
