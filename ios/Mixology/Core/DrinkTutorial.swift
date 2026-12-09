import Foundation

/// The overhead build tutorial for a house drink: one short bird's-eye Seedance clip per build step,
/// stored with the Shake School clips under the id "drink:<drink id>:<step index>".
enum DrinkTutorial {
    static let prefix = "drink:"

    /// The clip id for one step, or nil if the drink id or step can't be a clip id (the server accepts
    /// lowercase letters, digits and dashes, and step numbers up to 99).
    static func clipID(drinkID: String, step: Int) -> String? {
        guard (1...60).contains(drinkID.count),
              drinkID.allSatisfy({ ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }),
              (0...99).contains(step) else { return nil }
        return "\(prefix)\(drinkID):\(step)"
    }

    static func isDrinkClip(_ id: String) -> Bool { id.hasPrefix(prefix) }

    /// What the server needs to write the overhead prompt for one step.
    static func renderFields(for drink: HouseDrink, step: Int) -> [String: Any] {
        guard drink.steps.indices.contains(step) else { return [:] }
        return [
            "step": drink.steps[step],
            "drink_name": drink.name,
            "glass": drink.glass,
            "ice": drink.ice.lowercased() == "none" ? "" : drink.ice,
            "ingredients": drink.ingredients.prefix(12).map { "\($0.amount) \($0.item)" },
        ]
    }

    /// What Hope says on each step: the step, and on the last one the garnish.
    static func spoken(_ drink: HouseDrink, step: Int) -> String {
        guard drink.steps.indices.contains(step) else { return "" }
        let s = drink.steps[step]
        let lead = step == 0 ? "\(drink.name). Step one. " : "Step \(step + 1). "
        return lead + s + (s.hasSuffix(".") ? "" : ".")
    }

    /// How many of a drink's steps have a clip ready to play.
    static func readyCount(_ drink: HouseDrink, has: (String) -> Bool) -> Int {
        drink.steps.indices.filter { clipID(drinkID: drink.id, step: $0).map(has) ?? false }.count
    }
}
