import Foundation

/// One measured attempt as stored with a session.
struct AttemptRecord: Codable, Hashable {
    var kind: TechniqueKind
    var score: Int
    var values: [String: Double]

    init(kind: TechniqueKind, score: Int, values: [String: Double]) {
        self.kind = kind
        self.score = score
        self.values = values
    }

    init(_ a: AttemptResult) {
        kind = a.kind
        score = a.score
        values = Dictionary(uniqueKeysWithValues: a.values.map { ($0.key.rawValue, ($0.value * 100).rounded() / 100) })
    }

    func value(_ m: Metric) -> Double? { values[m.rawValue] }
}

enum SessionMode: String, Codable { case technique, recipe }

/// Value snapshot of a saved session, used by all progress maths.
struct SessionSnapshot: Hashable, Codable {
    var id: UUID
    var mode: SessionMode
    var refID: String
    var title: String
    var startedAt: Date
    var duration: Double
    var attempts: [AttemptRecord]
    var targetAttempts: Int
    var completed: Bool
    var faultCounts: [String: Int]

    var scores: [Int] { attempts.map(\.score) }
    var avgScore: Int { scores.isEmpty ? 0 : scores.reduce(0, +) / scores.count }
    var bestScore: Int { scores.max() ?? 0 }
    var perfectCount: Int { scores.filter { $0 >= 95 }.count }
    var pourErrors: [Double] { attempts.filter { $0.kind == .pour }.compactMap { $0.value(.pourError) } }
}

enum XP {
    /// A point per 10 score per attempt, +10 per near-perfect attempt, +20 for finishing a session, +30 more for a finished drink.
    static func forSession(_ s: SessionSnapshot) -> Int {
        let base = s.scores.reduce(0) { $0 + Int((Double($1) / 10).rounded()) }
        let finish = s.completed ? (s.mode == .recipe ? 50 : 20) : 0
        return base + s.perfectCount * 10 + finish
    }

    static func threshold(level: Int) -> Int { 100 * (level - 1) * level / 2 }

    static func level(for xp: Int) -> Int {
        var l = 1
        while threshold(level: l + 1) <= xp { l += 1 }
        return l
    }

    static func levelProgress(for xp: Int) -> Double {
        let l = level(for: xp)
        let lo = threshold(level: l), hi = threshold(level: l + 1)
        return Double(xp - lo) / Double(max(1, hi - lo))
    }

    static func title(for level: Int) -> String {
        switch level {
        case ..<3: return "Barback"
        case 3..<5: return "Bartender"
        case 5..<8: return "Head Bartender"
        case 8..<12: return "Bar Manager"
        case 12..<18: return "Mixologist"
        default: return "Master Mixologist"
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
    enum Kind: Hashable {
        case accuratePours(withinPct: Double)
        case techniqueScore(TechniqueKind, min: Int)
        case recipes
        case recipeScore(Int)
        case attempts
        case perfect
        case techniques
    }
    var id: String
    var title: String
    var kind: Kind
    var goal: Int
    var xp: Int
}

/// Progress, computed from sessions on demand (nothing extra to store or drift).
struct Stats {
    var sessions: [SessionSnapshot]
    var calendar: Calendar = .current
    var now: Date = Date()

    var allAttempts: [AttemptRecord] { sessions.flatMap(\.attempts) }
    var totalAttempts: Int { sessions.reduce(0) { $0 + $1.attempts.count } }
    var perfectCount: Int { sessions.reduce(0) { $0 + $1.perfectCount } }
    var pourErrors: [Double] { sessions.flatMap(\.pourErrors) }
    var bestPourError: Double? { pourErrors.map(abs).min() }
    var drinksMade: Int { sessions.filter { $0.mode == .recipe && $0.completed }.count }
    var distinctDrinks: Set<String> { Set(sessions.filter { $0.mode == .recipe && $0.completed }.map(\.refID)) }
    var techniquesTried: Set<TechniqueKind> { Set(allAttempts.map(\.kind)) }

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

    func sessionsOn(_ day: Date) -> [SessionSnapshot] { sessions.filter { calendar.isDate($0.startedAt, inSameDayAs: day) } }

    private var activeDays: Set<Date> { Set(sessions.filter { !$0.attempts.isEmpty }.map { calendar.startOfDay(for: $0.startedAt) }) }

    /// Consecutive days with practice, ending today (or yesterday if nothing yet today).
    var streak: Int {
        let days = activeDays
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
        var best = 0, run = 0
        var prev: Date?
        for d in activeDays.sorted() {
            if let p = prev, calendar.date(byAdding: .day, value: 1, to: p) == d { run += 1 } else { run = 1 }
            best = max(best, run)
            prev = d
        }
        return best
    }

    var weekAttempts: Int {
        guard let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return 0 }
        return sessions.filter { $0.startedAt >= start }.reduce(0) { $0 + $1.attempts.count }
    }

    /// Longest run of pours within ±pct inside a single session.
    func bestPourRun(withinPct pct: Double) -> Int {
        sessions.map { s in
            var best = 0, run = 0
            for e in s.pourErrors { if abs(e) <= pct { run += 1; best = max(best, run) } else { run = 0 } }
            return best
        }.max() ?? 0
    }

    func personalBest(_ ref: String) -> Int { sessions.filter { $0.refID == ref }.map(\.bestScore).max() ?? 0 }

    /// Average accuracy of the last 20 pours (absolute % error).
    var recentPourAccuracy: Double? {
        let last = Array(pourErrors.suffix(20))
        return last.isEmpty ? nil : Stat.mean(last.map(abs))
    }

    var unlocked: [Achievement] { Achievements.all.filter { $0.test(self) } }
}

enum Achievements {
    static let all: [Achievement] = [
        .init(id: "firstPour", title: "First Pour", detail: "Measure your first free pour", symbol: "drop.fill") { !$0.pourErrors.isEmpty },
        .init(id: "bullseye", title: "Bullseye", detail: "A pour within 2% of target", symbol: "scope") { ($0.bestPourError ?? 100) <= 2 },
        .init(id: "sharpshooter", title: "Sharpshooter", detail: "3 pours in a row within ±5%", symbol: "target") { $0.bestPourRun(withinPct: 5) >= 3 },
        .init(id: "ironWrist", title: "Iron Wrist", detail: "Shake 10 s+ at 3.5 Hz or faster", symbol: "bolt.fill") { s in
            s.allAttempts.contains { $0.kind == .shake && ($0.value(.shakeRate) ?? 0) >= 3.5 && ($0.value(.shakeTime) ?? 0) >= 10 }
        },
        .init(id: "silkStir", title: "Silk Stir", detail: "Score 90+ on a stir", symbol: "arrow.triangle.2.circlepath") { s in
            s.allAttempts.contains { $0.kind == .stir && $0.score >= 90 }
        },
        .init(id: "firstDrink", title: "First Round", detail: "Build a full recipe", symbol: "wineglass.fill") { $0.drinksMade >= 1 },
        .init(id: "menu5", title: "Back Bar", detail: "Build 5 different drinks", symbol: "list.bullet.rectangle.fill") { $0.distinctDrinks.count >= 5 },
        .init(id: "perfect", title: "Flawless", detail: "Score a perfect 100", symbol: "star.fill") { $0.allAttempts.contains { $0.score == 100 } },
        .init(id: "allRound", title: "All-Rounder", detail: "Practise pour, shake and stir", symbol: "square.grid.3x3.fill") { $0.techniquesTried.count == 3 },
        .init(id: "streak3", title: "Regular", detail: "3-day streak", symbol: "flame.fill") { $0.bestStreak >= 3 },
        .init(id: "streak7", title: "Industry Night", detail: "7-day streak", symbol: "moon.stars.fill") { $0.bestStreak >= 7 },
        .init(id: "century", title: "Century", detail: "100 measured attempts", symbol: "100.circle.fill") { $0.totalAttempts >= 100 },
        .init(id: "level5", title: "Head Bartender", detail: "Reach level 5", symbol: "crown.fill") { $0.level >= 5 },
    ]
}

enum DailyChallenges {
    static let pool: [Challenge] = [
        .init(id: "pours3", title: "3 pours within ±5%", kind: .accuratePours(withinPct: 5), goal: 3, xp: 40),
        .init(id: "shake2", title: "2 shakes scoring 85+", kind: .techniqueScore(.shake, min: 85), goal: 2, xp: 35),
        .init(id: "stir2", title: "2 stirs scoring 85+", kind: .techniqueScore(.stir, min: 85), goal: 2, xp: 35),
        .init(id: "drink1", title: "Build a full recipe", kind: .recipes, goal: 1, xp: 40),
        .init(id: "drink85", title: "Build a drink scoring 85+", kind: .recipeScore(85), goal: 1, xp: 50),
        .init(id: "attempts15", title: "15 measured attempts", kind: .attempts, goal: 15, xp: 30),
        .init(id: "perfect1", title: "Land a 95+ attempt", kind: .perfect, goal: 1, xp: 35),
        .init(id: "allthree", title: "Pour, shake and stir today", kind: .techniques, goal: 3, xp: 35),
        .init(id: "pours10", title: "10 pours within ±10%", kind: .accuratePours(withinPct: 10), goal: 10, xp: 45),
        .init(id: "drinks2", title: "Build 2 recipes", kind: .recipes, goal: 2, xp: 50),
    ]

    /// Three per day, picked deterministically so they're the same all day.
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
        let attempts = sessions.flatMap(\.attempts)
        switch c.kind {
        case let .accuratePours(pct): return sessions.flatMap(\.pourErrors).filter { abs($0) <= pct }.count
        case let .techniqueScore(kind, min): return attempts.filter { $0.kind == kind && $0.score >= min }.count
        case .recipes: return sessions.filter { $0.mode == .recipe && $0.completed }.count
        case let .recipeScore(min): return sessions.contains { $0.mode == .recipe && $0.completed && $0.avgScore >= min } ? 1 : 0
        case .attempts: return attempts.count
        case .perfect: return attempts.filter { $0.score >= 95 }.count
        case .techniques: return Set(attempts.map(\.kind)).count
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

    static func one(_ v: Double) -> String { String(format: "%.1f", v) }
}
