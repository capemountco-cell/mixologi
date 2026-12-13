import Foundation
import Observation

/// Your own changes to house specs, kept on this phone. They apply when you're not on a team;
/// on a team, the specs your lead sends are the ones everyone follows.
@MainActor
@Observable
final class RecipeEdits {
    static let shared = RecipeEdits()
    private static let key = "houseBook.localEdits.v1"

    private(set) var specs: [String: DrinkSpec] = [:]

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.key),
           let s = try? JSONDecoder().decode([String: DrinkSpec].self, from: d) {
            specs = s
        }
    }

    func isEdited(_ id: String) -> Bool { specs[id] != nil }

    func save(_ spec: DrinkSpec, for id: String) {
        specs[id] = spec.cleaned
        persist()
    }

    /// Back to the printed book for this drink.
    func reset(_ id: String) {
        specs[id] = nil
        persist()
    }

    func apply(to book: [HouseDrink]) -> [HouseDrink] {
        book.map { d in specs[d.id].map { d.applying($0) } ?? d }
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(specs) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}
