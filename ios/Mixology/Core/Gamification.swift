import Foundation

/// Value snapshot of a saved session, used by all progress maths.
struct SessionSnapshot: Hashable, Codable {
    var id: UUID
    var exerciseID: String
    var startedAt: Date
    var duration: Double
    var repScores: [Int]
    var targetReps: Int
    var faultCounts: [String: Int]

    var reps: Int { repScores.count }
    var avgScore: Int { repScores.isEmpty ? 0 : repScores.reduce(0, +) / repScores.count }
    var bestScore: Int { repScores.max() ?? 0 }
    var perfectReps: Int { repScores.filter { $0 >= 95 }.count }
    var completedTarget: Bool { targetReps > 0 && reps >= targetReps }
}

enum XP {
    /// XP for one session: a point per 10 score per rep, +10 per perfect rep, +20 for finishing the set.
    static func forSession(_ s: SessionSnapshot) -> Int {
        let base = s.repScores.reduce(0) { $0 + Int((Double($1) / 10).rounded()) }
        return base + s.perfectReps * 10 + (s.completedTarget ? 20 : 0)
    }

    /// Total XP needed to reach `level` (level 1 = 0).
    static func threshold(level: Int) -> Int { 100 * (level - 1) * level / 2 }

    static func level(for xp: Int) -> Int {
        var l = 1
        while threshold(level: l + 1) <= xp { l += 1 }
        return l
    }

    /// 0...1 progress through the current level.
    static func levelProgress(for xp: Int) -> Double {
        let l = level(for: xp)
        let lo = threshold(level: l), hi = threshold(level: l + 1)
        return Double(xp - lo) / Double(max(1, hi - lo))
    }

    static func title(for level: Int) -> String {
        switch level {
        case ..<3: return "Rookie"
        case 3..<5: return "Mover"
        case 5..<8: return "Athlete"
        case 8..<12: return "Pro"
        case 12..<18: return "Elite"
        default: return "Legend"
        }
    }
}

struct Achievement: Identifiable, Hashable {
    var id: String
    var title: String
    var detail: String
    var symbol: String
    var test: (Stats) -> Bool

    static func == (a: Achievement, b: Achievement) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Challenge: Identifiable, Hashable {
    enum Kind: Hashable { case reps(exercise: String?, minScore: Int), perfectReps, sessions, setAvg(Int), exercises }
    var id: String
    var title: String
    var kind: Kind
    var goal: Int
    var xp: Int
}

/// Aggregated progress, computed from sessions on demand (nothing extra to store or drift).
struct Stats {
    var sessions: [SessionSnapshot]
    var calendar: Calendar = .current
    var now: Date = Date()

    var totalReps: Int { sessions.reduce(0) { $0 + $1.reps } }
    var perfectReps: Int { sessions.reduce(0) { $0 + $1.perfectReps } }
    var bestSessionAvg: Int { sessions.filter { $0.reps >= 3 }.map(\.avgScore).max() ?? 0 }
    var exercisesTried: Set<String> { Set(sessions.filter { $0.reps > 0 }.map(\.exerciseID)) }
    var completedSets: Int { sessions.filter(\.completedTarget).count }

    var sessionXP: Int { sessions.reduce(0) { $0 + XP.forSession($1) } }
    var challengeXP: Int {
        let days = Set(sessions.map { calendar.startOfDay(for: $0.startedAt) })
        return days.reduce(0) { acc, day in
            acc + DailyChallenges.forDay(day, calendar: calendar)
                .filter { DailyChallenges.progress($0, sessions: sessionsOn(day)) >= $0.goal }
                .reduce(0) { $0 + $1.xp }
        }
    }
    var totalXP: Int { sessionXP + challengeXP }
    var level: Int { XP.level(for: totalXP) }

    func sessionsOn(_ day: Date) -> [SessionSnapshot] {
        sessions.filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
    }

    /// Consecutive days with a session, ending today (or yesterday if nothing yet today).
    var streak: Int {
        let days = Set(sessions.filter { $0.reps > 0 }.map { calendar.startOfDay(for: $0.startedAt) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) {
            guard let y = calendar.date(byAdding: .day, value: -1, to: day), days.contains(y) else { return 0 }
            day = y
        }
        var n = 0
        while days.contains(day) {
            n += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return n
    }

    var bestStreak: Int {
        let days = Set(sessions.filter { $0.reps > 0 }.map { calendar.startOfDay(for: $0.startedAt) }).sorted()
        var best = 0, run = 0
        var prev: Date?
        for d in days {
            if let p = prev, calendar.date(byAdding: .day, value: 1, to: p) == d { run += 1 } else { run = 1 }
            best = max(best, run)
            prev = d
        }
        return best
    }

    var weekReps: Int {
        guard let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return 0 }
        return sessions.filter { $0.startedAt >= start }.reduce(0) { $0 + $1.reps }
    }

    func personalBest(exercise: String) -> Int {
        sessions.filter { $0.exerciseID == exercise }.map(\.bestScore).max() ?? 0
    }

    var unlocked: [Achievement] { Achievements.all.filter { $0.test(self) } }
}

enum Achievements {
    static let all: [Achievement] = [
        .init(id: "first", title: "First Rep", detail: "Complete your first rep", symbol: "figure.walk") { $0.totalReps >= 1 },
        .init(id: "perfect", title: "Flawless", detail: "Score a perfect 100 rep", symbol: "star.fill") { s in
            s.sessions.contains { $0.repScores.contains(100) }
        },
        .init(id: "set", title: "Set Finisher", detail: "Finish a full set", symbol: "checkmark.seal.fill") { $0.completedSets >= 1 },
        .init(id: "reps100", title: "Century", detail: "100 total reps", symbol: "100.circle.fill") { $0.totalReps >= 100 },
        .init(id: "reps500", title: "Workhorse", detail: "500 total reps", symbol: "flame.fill") { $0.totalReps >= 500 },
        .init(id: "streak3", title: "On a Roll", detail: "3-day streak", symbol: "bolt.fill") { $0.bestStreak >= 3 },
        .init(id: "streak7", title: "Unstoppable", detail: "7-day streak", symbol: "bolt.heart.fill") { $0.bestStreak >= 7 },
        .init(id: "formMaster", title: "Form Master", detail: "Average 90+ across a set", symbol: "rosette") { $0.bestSessionAvg >= 90 },
        .init(id: "allRounder", title: "All-Rounder", detail: "Try every exercise", symbol: "square.grid.3x3.fill") {
            $0.exercisesTried.isSuperset(of: Set(ExerciseCatalog.all.map(\.id)))
        },
        .init(id: "perfect25", title: "Precision", detail: "25 perfect reps", symbol: "scope") { $0.perfectReps >= 25 },
        .init(id: "level5", title: "Athlete", detail: "Reach level 5", symbol: "trophy.fill") { $0.level >= 5 },
    ]
}

enum DailyChallenges {
    static let pool: [Challenge] = [
        .init(id: "squat15", title: "15 squats scoring 80+", kind: .reps(exercise: "squat", minScore: 80), goal: 15, xp: 40),
        .init(id: "perfect3", title: "Land 3 perfect reps", kind: .perfectReps, goal: 3, xp: 40),
        .init(id: "sessions2", title: "Complete 2 sessions", kind: .sessions, goal: 2, xp: 30),
        .init(id: "reps30", title: "30 reps of anything", kind: .reps(exercise: nil, minScore: 0), goal: 30, xp: 30),
        .init(id: "avg85", title: "Finish a set averaging 85+", kind: .setAvg(85), goal: 1, xp: 50),
        .init(id: "lunge12", title: "12 lunges scoring 75+", kind: .reps(exercise: "lunge", minScore: 75), goal: 12, xp: 40),
        .init(id: "pushup10", title: "10 push-ups scoring 75+", kind: .reps(exercise: "pushup", minScore: 75), goal: 10, xp: 40),
        .init(id: "press8", title: "8 push presses scoring 80+", kind: .reps(exercise: "pushpress", minScore: 80), goal: 8, xp: 50),
        .init(id: "variety2", title: "Train 2 different exercises", kind: .exercises, goal: 2, xp: 35),
        .init(id: "curl12", title: "12 curls scoring 80+", kind: .reps(exercise: "curl", minScore: 80), goal: 12, xp: 35),
    ]

    /// Three challenges per day, picked deterministically so they're the same all day on every device.
    static func forDay(_ day: Date, calendar: Calendar = .current) -> [Challenge] {
        let ordinal = calendar.ordinality(of: .day, in: .era, for: day) ?? 0
        var picked: [Challenge] = []
        var i = ordinal &* 7
        while picked.count < 3 {
            let c = pool[((i % pool.count) + pool.count) % pool.count]
            if !picked.contains(c) { picked.append(c) }
            i += 3
        }
        return picked
    }

    static func progress(_ c: Challenge, sessions: [SessionSnapshot]) -> Int {
        switch c.kind {
        case let .reps(exercise, minScore):
            return sessions.filter { exercise == nil || $0.exerciseID == exercise }
                .reduce(0) { $0 + $1.repScores.filter { $0 >= minScore }.count }
        case .perfectReps: return sessions.reduce(0) { $0 + $1.perfectReps }
        case .sessions: return sessions.filter { $0.reps > 0 }.count
        case let .setAvg(min): return sessions.contains { $0.completedTarget && $0.avgScore >= min } ? 1 : 0
        case .exercises: return Set(sessions.filter { $0.reps > 0 }.map(\.exerciseID)).count
        }
    }
}

enum Fmt {
    static func num(_ v: Double) -> String {
        guard v.isFinite else { return "–" }
        return String(Int(v.rounded()))
    }

    static func duration(_ s: Double) -> String {
        let t = Int(s.rounded())
        return t >= 60 ? "\(t / 60)m \(t % 60)s" : "\(t)s"
    }

    static func speed(_ mps: Double) -> String { String(format: "%.2f", abs(mps)) }
}
