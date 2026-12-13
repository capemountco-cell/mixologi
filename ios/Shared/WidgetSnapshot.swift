import Foundation

/// What the home- and lock-screen widgets show. The app writes it to the shared App Group after
/// every team refresh and study answer; the widget extension only reads it.
struct WidgetSnapshot: Codable, Equatable {
    struct Change: Codable, Equatable {
        var id: String
        var drink: String
        var author: String
        var summary: String
        var note: String
        /// File names inside the App Group folder (written by the app), or nil.
        var authorFace: String?
        var drinkPhoto: String?
        var mine: Bool
        var seen: Int
        var total: Int
        var date: Date
    }

    struct Person: Codable, Equatable, Identifiable {
        var id: String
        var name: String
        var face: String?
        var seen: Bool
        var memorised: Int?
        var total: Int?
    }

    var lead = false
    var teamName: String?
    /// Mixologist: the newest change you haven't opened. Lead: the newest change you made.
    var change: Change?
    var memorised = 0
    var total = 0
    var due = 0
    var nextDrink: String?
    var nextDrinkPhoto: String?
    var team: [Person] = []

    static let placeholder = WidgetSnapshot(
        lead: false, teamName: "The Black Door",
        change: Change(id: "demo", drink: "The Black Door", author: "T. St. John",
                       summary: "Fresh Espresso 1.5 oz → 1 oz · + .25 oz Giffard Mûre", note: "Less bitter, more berry.",
                       authorFace: nil, drinkPhoto: nil, mine: false, seen: 4, total: 6, date: Date()),
        memorised: 9, total: 18, due: 3, nextDrink: "Phat Mints",
        team: [Person(id: "1", name: "Marcus", face: nil, seen: true, memorised: 14, total: 18),
               Person(id: "2", name: "Ana", face: nil, seen: true, memorised: 11, total: 18),
               Person(id: "3", name: "Liam Carter", face: nil, seen: false, memorised: 6, total: 18),
               Person(id: "4", name: "Jordan", face: nil, seen: false, memorised: 3, total: 18)])
}

/// The App Group both the app and the widgets can read. Builds without the App Group entitlement
/// (some sideloading tools strip it) get nil here, and the widgets show their placeholder.
enum SharedStore {
    static let group = "group.app.mixology.coach"
    static let widgetKey = "widget.snapshot.v1"

    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }
    static var defaults: UserDefaults? { folder == nil ? nil : UserDefaults(suiteName: group) }

    static func load() -> WidgetSnapshot? {
        guard let d = defaults?.data(forKey: widgetKey) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(WidgetSnapshot.self, from: d)
    }

    @discardableResult
    static func save(_ s: WidgetSnapshot) -> Bool {
        guard let defaults else { return false }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        guard let d = try? enc.encode(s) else { return false }
        if defaults.data(forKey: widgetKey) == d { return false }
        defaults.set(d, forKey: widgetKey)
        return true
    }

    static func file(_ name: String) -> URL? { folder?.appendingPathComponent("widget", isDirectory: true).appendingPathComponent(name) }

    static func write(_ data: Data, as name: String) {
        guard let url = file(name) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? Data(contentsOf: url)) == data { return }
        try? data.write(to: url, options: .atomic)
    }

    static func read(_ name: String?) -> Data? {
        guard let name, let url = file(name) else { return nil }
        return try? Data(contentsOf: url)
    }
}

/// Links the widgets open in the app.
enum WidgetLink {
    static let tonight = URL(string: "mixology://open/tonight")!
    static let book = URL(string: "mixology://open/book")!
    static let practice = URL(string: "mixology://open/practice")!
    static let study = URL(string: "mixology://open/study")!
    static let team = URL(string: "mixology://open/team")!
    static let changeSpec = URL(string: "mixology://open/change-spec")!
    static let remind = URL(string: "mixology://open/remind")!
    static func change(_ id: String) -> URL { URL(string: "mixology://change/\(id)")! }
}
