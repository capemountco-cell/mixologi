import Foundation

/// What Hope is told before a live conversation: the house specs (as the team has them now) and what this talk is for.
enum HopeContext {
    /// One compact block per drink, enough to check a recited spec line by line.
    static func spec(_ d: HouseDrink) -> String {
        var s = "\(d.name) (\(d.style)): "
        s += d.ingredients.map(\.line).joined(separator: ", ")
        s += ". Glass: \(d.glass). Ice: \(d.ice). Garnish: \(d.garnish)."
        s += " Steps: " + d.steps.enumerated().map { "\($0.offset + 1)) \($0.element)" }.joined(separator: " ")
        return s
    }

    static func book(_ drinks: [HouseDrink]) -> String {
        "HOUSE BOOK (\(HouseBook.title)), the only specs to use:\n" + drinks.map(spec).joined(separator: "\n")
    }

    enum Purpose: Equatable {
        /// Quiz across the whole book.
        case quiz
        /// The bartender recites one drink's spec from memory.
        case recite(String)
        /// Open questions about one drink.
        case ask(String)
    }

    static func context(_ purpose: Purpose, drinks: [HouseDrink]) -> String {
        var s = book(drinks)
        switch purpose {
        case .quiz:
            s += "\n\nTHIS TALK: a spoken quiz across the house book. Ask about one drink at a time (ingredients and amounts, glass, ice, garnish, or build order), wait for the answer, say if it's right, give the correct answer if not, then move on. Mix easy and hard. Keep it brisk."
        case let .recite(id):
            if let d = drinks.first(where: { $0.id == id }) {
                s += "\n\nTHIS TALK: the bartender will recite \(d.name) from memory. House spec to check against: \(spec(d)) Listen to the whole recital, then say what was right and list every missing or wrong item with the correct version. Offer to go again."
            }
        case let .ask(id):
            if let d = drinks.first(where: { $0.id == id }) {
                s += "\n\nTHIS TALK: questions about \(d.name). House spec: \(spec(d)) Answer from the house book."
            }
        }
        return s
    }

    /// The hidden first message that gets Hope to open the conversation.
    static func opening(_ purpose: Purpose, drinks: [HouseDrink]) -> String {
        switch purpose {
        case .quiz:
            return "(The bartender just opened a spoken quiz. Greet them in a few words and ask your first question.)"
        case let .recite(id):
            let name = drinks.first { $0.id == id }?.name ?? "the drink"
            return "(The bartender wants to recite \(name) from memory. In one short sentence, ask them to say the full spec: ingredients with amounts, glass, ice, garnish and the build.)"
        case let .ask(id):
            let name = drinks.first { $0.id == id }?.name ?? "this drink"
            return "(The bartender opened a chat about \(name). In one short sentence, ask what they'd like to know.)"
        }
    }
}
