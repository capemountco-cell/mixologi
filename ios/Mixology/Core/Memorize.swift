import Foundation

/// Small deterministic random source so quizzes are testable and repeatable.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct QuizQuestion: Identifiable, Hashable {
    enum Kind: String, CaseIterable { case glass, ice, garnish, style, amount, ingredient, nameFromMenu, firstStep }
    var id: String { "\(drinkID)-\(kind.rawValue)-\(prompt.hashValue)" }
    var drinkID: String
    var kind: Kind
    var prompt: String
    var choices: [String]
    var answer: Int

    var correctText: String { choices[answer] }
}

/// Turns a spec into multiple-choice recall questions. Wrong answers come from the rest of the
/// book, so they are always believable (another house glass, another house garnish…).
enum QuizMaker {
    static let ounceLadder = [".25 oz", ".5 oz", ".75 oz", "1 oz", "1.25 oz", "1.5 oz", "2 oz", "2.5 oz", "3 oz"]

    static func questions(for d: HouseDrink, book: [HouseDrink] = HouseBook.drinks, count: Int = 3,
                          seed: UInt64) -> [QuizQuestion] {
        var rng = SeededRandom(seed: seed ^ stableHash(d.id))
        var kinds = QuizQuestion.Kind.allCases.shuffled(using: &rng)
        // Always ask about the amounts at least once: that's what people forget first.
        if let a = kinds.firstIndex(of: .amount) { kinds.swapAt(0, a) }
        var out: [QuizQuestion] = []
        for k in kinds where out.count < count {
            if let q = make(k, d, book, &rng) { out.append(q) }
        }
        return out
    }

    static func make(_ kind: QuizQuestion.Kind, _ d: HouseDrink, _ book: [HouseDrink],
                     _ rng: inout SeededRandom) -> QuizQuestion? {
        let others = book.filter { $0.id != d.id }
        switch kind {
        case .glass:
            return pick(d, kind, "What glass does \(d.name) go in?", d.glass, others.map(\.glass), &rng)
        case .ice:
            return pick(d, kind, "What ice for \(d.name)?", d.ice, others.map(\.ice) + ["Crushed", "None", "King Cube", "Rocks"], &rng)
        case .garnish:
            guard d.garnish != "N/A" else { return nil }
            return pick(d, kind, "What's the garnish on \(d.name)?", d.garnish, others.map(\.garnish).filter { $0 != "N/A" }, &rng)
        case .style:
            return pick(d, kind, "How is \(d.name) made?", d.style, others.map(\.style), &rng)
        case .amount:
            let pours = d.ingredients.filter { $0.ounces != nil }
            guard let ing = pours.randomElement(using: &rng) else { return nil }
            let wrong = ounceLadder.filter { normal($0) != normal(ing.amount) }
            return pick(d, kind, "How much \(ing.item) in \(d.name)?", ing.amount, wrong, &rng)
        case .ingredient:
            let mine = Set(d.ingredients.map { $0.item.lowercased() })
            guard let right = d.ingredients.filter({ $0.ounces != nil }).randomElement(using: &rng) else { return nil }
            let wrong = others.flatMap(\.ingredients).map(\.item).filter { !mine.contains($0.lowercased()) }
            return pick(d, kind, "Which of these goes into \(d.name)?", right.item, wrong, &rng)
        case .nameFromMenu:
            guard !d.menu.isEmpty else { return nil }
            return pick(d, kind, "Which drink is this?\n\(d.menu)", d.name, others.map(\.name), &rng)
        case .firstStep:
            guard let first = d.steps.first else { return nil }
            return pick(d, kind, "First step for \(d.name)?", first, others.compactMap(\.steps.first), &rng)
        }
    }

    /// The build steps in a scrambled order (never the right one) for the "put it in order" drill.
    static func scrambledSteps(_ d: HouseDrink, seed: UInt64) -> [String] {
        guard d.steps.count > 1, Set(d.steps).count == d.steps.count else { return d.steps }
        var rng = SeededRandom(seed: seed)
        var s = d.steps
        repeat { s.shuffle(using: &rng) } while s == d.steps
        return s
    }

    /// FNV-1a, stable across launches (String.hashValue is not).
    static func stableHash(_ s: String) -> UInt64 {
        s.utf8.reduce(0xCBF2_9CE4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    private static func normal(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "0.", with: ".").trimmingCharacters(in: .whitespaces)
    }

    private static func pick(_ d: HouseDrink, _ kind: QuizQuestion.Kind, _ prompt: String, _ right: String,
                             _ pool: [String], _ rng: inout SeededRandom) -> QuizQuestion? {
        var seen = Set([normal(right)])
        var wrong: [String] = []
        for w in pool.shuffled(using: &rng) where !seen.contains(normal(w)) {
            seen.insert(normal(w))
            wrong.append(w)
            if wrong.count == 3 { break }
        }
        guard wrong.count >= 2 else { return nil }
        var choices = wrong + [right]
        choices.shuffle(using: &rng)
        return QuizQuestion(drinkID: d.id, kind: kind, prompt: prompt, choices: choices, answer: choices.firstIndex(of: right)!)
    }
}

/// Leitner-style spaced repetition: each drink climbs a box when you get it right and drops to
/// the start when you miss it. Higher boxes come back less often.
struct MemoryDeck: Codable, Equatable {
    struct Card: Codable, Equatable {
        var box = 0
        var due = Date.distantPast
        var seen = 0
        var correct = 0
        var lastSeen: Date?
    }

    /// Wait before a drink is due again, per box (seconds): now, 10 min, 1 h, 8 h, 1 day, 3 days, 1 week.
    static let intervals: [TimeInterval] = [0, 600, 3600, 8 * 3600, 86400, 3 * 86400, 7 * 86400]
    static let memorisedBox = 4

    var cards: [String: Card] = [:]

    func card(_ id: String) -> Card { cards[id] ?? Card() }

    mutating func record(_ id: String, correct: Bool, now: Date = Date()) {
        var c = card(id)
        c.seen += 1
        c.lastSeen = now
        if correct {
            c.correct += 1
            c.box = min(c.box + 1, Self.intervals.count - 1)
        } else {
            c.box = 0
        }
        c.due = now.addingTimeInterval(Self.intervals[c.box])
        cards[id] = c
    }

    func isMemorised(_ id: String) -> Bool { card(id).box >= Self.memorisedBox }

    /// 0…1 for progress rings.
    func strength(_ id: String) -> Double { Double(card(id).box) / Double(Self.intervals.count - 1) }

    func memorisedCount(_ ids: [String]) -> Int { ids.filter(isMemorised).count }

    /// Drinks to study now: never seen or past due, weakest first, keeping book order on ties.
    func due(_ ids: [String], now: Date = Date(), limit: Int = 5) -> [String] {
        let order = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        return ids.filter { card($0).due <= now }
            .sorted { (card($0).box, order[$0]!) < (card($1).box, order[$1]!) }
            .prefix(limit).map { $0 }
    }

    /// A drink counts as known this round when you said the spec right and got most questions.
    static func passed(selfGrade: Bool, right: Int, of total: Int) -> Bool {
        selfGrade && (total == 0 || Double(right) / Double(total) >= 0.66)
    }
}
