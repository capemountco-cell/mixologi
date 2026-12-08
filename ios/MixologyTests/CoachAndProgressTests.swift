import XCTest
@testable import Mixology

final class CoachEngineTests: XCTestCase {
    private func rep(_ i: Int, score: Int, failing: [String] = []) -> RepResult {
        let checks = ExerciseCatalog.squat.checks.map { c in
            CheckResult(id: c.id, label: c.label, value: 0, credit: failing.contains(c.id) ? 0.2 : 1)
        }
        return RepResult(index: i, score: score, checks: checks, duration: 2, peakSpeed: 0.8, avgSpeed: 0.4, extreme: 90, endTime: 0)
    }

    func testCountsCleanRep() {
        var c = CoachEngine(spec: ExerciseCatalog.squat, target: 10)
        let (say, _) = c.repCompleted(rep(1, score: 80), now: 10)
        XCTAssertEqual(say?.text, "One.")
    }

    func testCorrectionNamesTheWorstFault() {
        var c = CoachEngine(spec: ExerciseCatalog.squat, target: 10)
        let (say, _) = c.repCompleted(rep(2, score: 50, failing: ["depth", "tempo"]), now: 10)
        XCTAssertEqual(say?.key, "depth")
        XCTAssertTrue(say!.text.hasPrefix("Two."))
        XCTAssertTrue(say!.text.contains("deeper"))
    }

    func testDoesNotRepeatSameCorrectionImmediately() {
        var c = CoachEngine(spec: ExerciseCatalog.squat, target: 10)
        _ = c.repCompleted(rep(1, score: 50, failing: ["depth"]), now: 10)
        let (second, _) = c.repCompleted(rep(2, score: 50, failing: ["depth"]), now: 13)
        XCTAssertEqual(second?.text, "Two.")
        let (third, _) = c.repCompleted(rep(3, score: 50, failing: ["depth"]), now: 25)
        XCTAssertEqual(third?.key, "depth")
        XCTAssertEqual(c.streak(for: "depth"), 3)
    }

    func testAsksAIEveryThirdRepAndAnnouncesLastOne() {
        var c = CoachEngine(spec: ExerciseCatalog.squat, target: 4)
        XCTAssertFalse(c.repCompleted(rep(1, score: 80), now: 1).askAI)
        XCTAssertFalse(c.repCompleted(rep(2, score: 80), now: 5).askAI)
        let third = c.repCompleted(rep(3, score: 80), now: 9)
        XCTAssertTrue(third.askAI)
        XCTAssertTrue(third.say!.text.hasSuffix("Last one!"))
    }

    func testFinalRepDefersToSetComplete() {
        var c = CoachEngine(spec: ExerciseCatalog.squat, target: 2)
        _ = c.repCompleted(rep(1, score: 90), now: 1)
        let last = c.repCompleted(rep(2, score: 90), now: 5)
        XCTAssertNil(last.say)
        XCTAssertTrue(last.askAI)
    }

    func testStaleAILineIsDropped() {
        let c = CoachEngine(spec: ExerciseCatalog.squat, target: 10)
        XCTAssertTrue(c.shouldPlayAI(requestedAt: 0, now: 3, isSetEnd: false))
        XCTAssertFalse(c.shouldPlayAI(requestedAt: 0, now: 8, isSetEnd: false))
        XCTAssertTrue(c.shouldPlayAI(requestedAt: 0, now: 30, isSetEnd: true))
    }

    func testAIContextOnlyHoldsMeasuredData() {
        let c = CoachEngine(spec: ExerciseCatalog.squat, target: 10, userName: "Sam")
        let ctx = c.aiContext(event: "set_end", reps: [rep(1, score: 70, failing: ["depth"]), rep(2, score: 90)], focus: "depth")
        XCTAssertEqual(ctx["exercise"] as? String, "Squat")
        XCTAssertEqual(ctx["avg_score"] as? Int, 80)
        XCTAssertEqual(ctx["name"] as? String, "Sam")
        XCTAssertEqual((ctx["fault_counts"] as? [String: Int])?["Depth, knee"], 1)
        XCTAssertTrue(JSONSerialization.isValidJSONObject(ctx))
    }

    func testVoiceSegmentsSplitSentences() {
        XCTAssertEqual(CoachVoiceSegments.split("Four. Keep your chest up! Last one!"), ["Four.", "Keep your chest up!", "Last one!"])
        XCTAssertEqual(CoachVoiceSegments.split("No punctuation"), ["No punctuation"])
    }
}

enum CoachVoiceSegments {
    static func split(_ s: String) -> [String] { CoachVoice.segments(s) }
}

final class GamificationTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func day(_ d: Int, hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
    }

    private func session(_ d: Int, ex: String = "squat", scores: [Int], target: Int = 10) -> SessionSnapshot {
        SessionSnapshot(id: UUID(), exerciseID: ex, startedAt: day(d), duration: 60, repScores: scores, targetReps: target, faultCounts: [:])
    }

    func testSessionXP() {
        let s = session(1, scores: [100, 95, 80], target: 3)
        // 10 + 10 + 8 base, 2 perfect × 10, +20 finished.
        XCTAssertEqual(XP.forSession(s), 28 + 20 + 20)
    }

    func testLevels() {
        XCTAssertEqual(XP.level(for: 0), 1)
        XCTAssertEqual(XP.level(for: 99), 1)
        XCTAssertEqual(XP.level(for: 100), 2)
        XCTAssertEqual(XP.level(for: 300), 3)
        XCTAssertEqual(XP.levelProgress(for: 200), 0.5, accuracy: 0.0001)
        XCTAssertEqual(XP.title(for: 1), "Rookie")
        XCTAssertEqual(XP.title(for: 20), "Legend")
    }

    func testStreakCountsBackFromToday() {
        let stats = Stats(sessions: [session(5, scores: [80]), session(6, scores: [80]), session(7, scores: [80])],
                          calendar: cal, now: day(7, hour: 20))
        XCTAssertEqual(stats.streak, 3)
        XCTAssertEqual(stats.bestStreak, 3)
    }

    func testStreakSurvivesUntilEndOfNextDay() {
        let stats = Stats(sessions: [session(5, scores: [80]), session(6, scores: [80])], calendar: cal, now: day(7))
        XCTAssertEqual(stats.streak, 2)
        let broken = Stats(sessions: [session(4, scores: [80])], calendar: cal, now: day(7))
        XCTAssertEqual(broken.streak, 0)
    }

    func testAchievements() {
        let stats = Stats(sessions: [session(1, scores: [100, 90, 95], target: 3)], calendar: cal, now: day(1))
        let ids = Set(stats.unlocked.map(\.id))
        XCTAssertTrue(ids.contains("first"))
        XCTAssertTrue(ids.contains("perfect"))
        XCTAssertTrue(ids.contains("set"))
        XCTAssertTrue(ids.contains("formMaster"))
        XCTAssertFalse(ids.contains("reps100"))
    }

    func testDailyChallengesAreStableAndDistinct() {
        let a = DailyChallenges.forDay(day(3), calendar: cal)
        let b = DailyChallenges.forDay(day(3, hour: 23), calendar: cal)
        XCTAssertEqual(a.map(\.id), b.map(\.id))
        XCTAssertEqual(Set(a.map(\.id)).count, 3)
    }

    func testChallengeProgress() {
        let todays = [session(2, scores: [85, 90, 70, 100]), session(2, ex: "lunge", scores: [80])]
        let reps80 = Challenge(id: "t", title: "", kind: .reps(exercise: "squat", minScore: 80), goal: 15, xp: 10)
        XCTAssertEqual(DailyChallenges.progress(reps80, sessions: todays), 3)
        let variety = Challenge(id: "v", title: "", kind: .exercises, goal: 2, xp: 10)
        XCTAssertEqual(DailyChallenges.progress(variety, sessions: todays), 2)
        let perfect = Challenge(id: "p", title: "", kind: .perfectReps, goal: 3, xp: 10)
        XCTAssertEqual(DailyChallenges.progress(perfect, sessions: todays), 1)
    }

    func testTotalXPIncludesCompletedChallenges() {
        let s = [session(2, scores: Array(repeating: 100, count: 30), target: 30)]
        let stats = Stats(sessions: s, calendar: cal, now: day(2))
        let expected = DailyChallenges.forDay(day(2), calendar: cal)
            .filter { DailyChallenges.progress($0, sessions: s) >= $0.goal }
            .reduce(0) { $0 + $1.xp }
        XCTAssertEqual(stats.challengeXP, expected)
        XCTAssertEqual(stats.totalXP, stats.sessionXP + expected)
    }
}

final class APITests: XCTestCase {
    func testRequestShape() throws {
        let api = MixologyAPI(deviceID: "test-device-0001")
        let req = try api.makeRequest(action: "speak", body: ["text": "Hi"])
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url, MixologyAPI.endpoint)
        let json = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
        XCTAssertEqual(json["action"] as? String, "speak")
        XCTAssertEqual(json["device_id"] as? String, "test-device-0001")
        XCTAssertEqual(json["text"] as? String, "Hi")
        // No secrets ever go in a request from the app.
        let raw = String(data: req.httpBody!, encoding: .utf8)!
        XCTAssertFalse(raw.lowercased().contains("sk-"))
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"))
    }

    func testDecodesSpeechReply() throws {
        let data = #"{"text":"Nice","audio_mp3":"SGVsbG8="}"#.data(using: .utf8)!
        let r = try JSONDecoder().decode(MixologyAPI.SpeechReply.self, from: data)
        XCTAssertEqual(r.audioData, "Hello".data(using: .utf8))
    }
}
