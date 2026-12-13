import Foundation

/// One thing Hope spotted in the Bar Scan photos (or the bartender typed in).
struct ScannedIngredient: Codable, Hashable, Identifiable {
    var name: String
    var category: String = "other"
    var id: String { BarScan.key(name) }
}

/// Pure logic behind Bar Scan: merging what each photo batch finds, and picking the house-book photos
/// that show the image model the look a new drink's photo should have.
enum BarScan {
    /// Most photos one scan keeps.
    static let maxPhotos = 60
    /// Photos per vision request.
    static let batchSize = 6
    /// Reference photos sent with each drink render.
    static let referenceCount = 3

    /// Case, spacing and "fresh"-insensitive key so "Fresh Lime" and "lime" count once.
    static func key(_ name: String) -> String {
        var s = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["fresh ", "a bottle of ", "bottle of "] where s.hasPrefix(prefix) { s.removeFirst(prefix.count) }
        s = s.replacingOccurrences(of: "  ", with: " ")
        for (plural, single) in [("limes", "lime"), ("lemons", "lemon"), ("oranges", "orange"), ("eggs", "egg")] where s == plural {
            s = single
        }
        return s
    }

    /// Adds newly found ingredients to the shelf, keeping the first spelling and order, skipping removed ones.
    static func merge(_ shelf: [ScannedIngredient], _ found: [ScannedIngredient], removed: Set<String> = []) -> [ScannedIngredient] {
        var out = shelf
        var seen = Set(shelf.map(\.id))
        for i in found {
            let name = i.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 40 else { continue }
            let k = key(name)
            guard !seen.contains(k), !removed.contains(k) else { continue }
            seen.insert(k)
            out.append(ScannedIngredient(name: name, category: i.category))
        }
        return out
    }

    /// The glass family a spec's glass belongs to, for matching reference photos.
    enum GlassFamily: String { case rocks, coupe, martini, flute, highball, wine }

    static func family(_ glass: String) -> GlassFamily {
        let g = glass.lowercased()
        if g.contains("flute") || g.contains("champagne") { return .flute }
        if g.contains("martini") || g.contains("cocktail glass") || g.contains("v-shaped") { return .martini }
        if g.contains("coupe") || g.contains("nick") { return .coupe }
        if g.contains("collins") || g.contains("highball") || g.contains("tall") || g.contains("mule") { return .highball }
        if g.contains("wine") || g.contains("spritz") || g.contains("goblet") { return .wine }
        return .rocks
    }

    /// House-book photos that set the look: the same glass first, then the strongest style anchors.
    static func references(forGlass glass: String, count: Int = referenceCount) -> [String] {
        let fam = family(glass)
        let sameGlass = HouseBook.drinks.filter { family($0.glass) == fam }.compactMap(\.photo)
        let anchors = ["drink-smoke-behind-the-door", "drink-black-door", "drink-blackberry-lemondrop", "drink-orange-you-glad"]
        var out: [String] = []
        for p in sameGlass.prefix(2) + anchors where !out.contains(p) && out.count < count { out.append(p) }
        return out
    }
}

/// Generated drink photos, kept as JPEGs in Application Support so saved recipes can show them.
enum DrinkPhotoStore {
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("drink-photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(_ file: String) -> URL { folder.appendingPathComponent(file) }

    @discardableResult
    static func save(_ data: Data, for recipeID: String) -> String? {
        let file = recipeID.replacingOccurrences(of: "/", with: "-") + ".jpg"
        do {
            try data.write(to: url(file), options: .atomic)
            return file
        } catch {
            return nil
        }
    }

    static func load(_ file: String) -> Data? { try? Data(contentsOf: url(file)) }

    /// The recipe's photo: the local file, else the server copy (cached back to disk for next time).
    static func photo(for r: Recipe) async -> Data? {
        if r.isClassic { return await ClassicPhotos.photo(for: r) }
        if let f = r.photo, let d = await Task.detached(operation: { Self.load(f) }).value { return d }
        guard let s = r.photoURL, let u = URL(string: s),
              let got = try? await URLSession.shared.data(from: u),
              (got.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        save(got.0, for: r.id)
        return got.0
    }

    static func delete(_ file: String?) {
        guard let file else { return }
        try? FileManager.default.removeItem(at: url(file))
    }
}
