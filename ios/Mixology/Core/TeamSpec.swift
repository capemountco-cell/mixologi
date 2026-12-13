import Foundation

/// The editable part of a house drink: what a team lead can change and what gets sent to the team.
struct DrinkSpec: Codable, Equatable {
    var ingredients: [HouseIngredient]
    var glass: String
    var ice: String
    var garnish: String
    var steps: [String]
    /// Added later: nil (as in older saved or sent specs) keeps the book's value.
    var menu: String?
    var batch: String?
    var components: [HouseComponent]?

    init(ingredients: [HouseIngredient], glass: String, ice: String, garnish: String, steps: [String],
         menu: String? = nil, batch: String? = nil, components: [HouseComponent]? = nil) {
        self.ingredients = ingredients
        self.glass = glass
        self.ice = ice
        self.garnish = garnish
        self.steps = steps
        self.menu = menu
        self.batch = batch
        self.components = components
    }

    init(_ d: HouseDrink) {
        self.init(ingredients: d.ingredients, glass: d.glass, ice: d.ice, garnish: d.garnish, steps: d.steps,
                  menu: d.menu, batch: d.batch, components: d.components)
    }

    /// Trims whitespace and drops empty lines so a stray blank row in the editor isn't a "change".
    var cleaned: DrinkSpec {
        func t(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return DrinkSpec(
            ingredients: ingredients
                .map { var i = $0; i.amount = t(i.amount); i.item = t(i.item); return i }
                .filter { !$0.item.isEmpty },
            glass: t(glass), ice: t(ice), garnish: t(garnish),
            steps: steps.map(t).filter { !$0.isEmpty },
            menu: menu.map(t), batch: batch.map(t),
            components: components.map { list in
                list.map { HouseComponent(name: t($0.name), lines: $0.lines.map(t).filter { !$0.isEmpty }) }
                    .filter { !$0.name.isEmpty || !$0.lines.isEmpty }
            })
    }
}

/// One itemised difference between two specs, as shown in the feed and the alert.
struct SpecChange: Codable, Equatable, Hashable {
    enum Kind: String, Codable { case added, removed, changed }
    var kind: Kind
    /// What changed: an ingredient name, "Glass", "Ice", "Garnish" or "Step 3".
    var label: String
    var old: String
    var new: String

    /// One short line: "Fresh Espresso 1.5 oz → 1 oz", "+ .25 oz Giffard Mûre", "− Step 6".
    var short: String {
        switch kind {
        case .changed: return "\(label) \(old) → \(new)"
        case .added: return "+ " + (new.isEmpty ? label : new)
        case .removed: return "− " + (old.isEmpty ? label : old)
        }
    }
}

enum SpecDiff {
    /// Every difference from `old` to `new`, in reading order: ingredients, glass, ice, garnish, steps.
    static func changes(from old: DrinkSpec, to new: DrinkSpec) -> [SpecChange] {
        let a = old.cleaned, b = new.cleaned
        var out: [SpecChange] = []

        // Ingredients are matched by name, so reordering alone isn't a change.
        func key(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        var remaining = b.ingredients
        for i in a.ingredients {
            if let n = remaining.firstIndex(where: { key($0.item) == key(i.item) }) {
                let j = remaining.remove(at: n)
                if i.amount != j.amount || i.item != j.item {
                    out.append(SpecChange(kind: .changed, label: j.item, old: i.amount, new: j.amount))
                } else if i.batched != j.batched || i.stage != j.stage {
                    out.append(SpecChange(kind: .changed, label: j.item, old: i.placement, new: j.placement))
                }
            } else {
                out.append(SpecChange(kind: .removed, label: i.item, old: i.line, new: ""))
            }
        }
        for j in remaining { out.append(SpecChange(kind: .added, label: j.item, old: "", new: j.line)) }

        // Fields an older spec leaves out (nil) aren't compared.
        var serve = [("Glass", a.glass, b.glass), ("Ice", a.ice, b.ice), ("Garnish", a.garnish, b.garnish)]
        if let x = a.menu, let y = b.menu { serve.insert(("Menu", x, y), at: 0) }
        if let x = a.batch, let y = b.batch { serve.append(("Batch", x, y)) }
        for (label, x, y) in serve where x != y {
            if x.isEmpty { out.append(SpecChange(kind: .added, label: label, old: "", new: "\(label): \(y)")) }
            else if y.isEmpty { out.append(SpecChange(kind: .removed, label: label, old: "\(label): \(x)", new: "")) }
            else { out.append(SpecChange(kind: .changed, label: label, old: x, new: y)) }
        }

        for n in 0..<max(a.steps.count, b.steps.count) {
            let label = "Step \(n + 1)"
            switch (n < a.steps.count ? a.steps[n] : nil, n < b.steps.count ? b.steps[n] : nil) {
            case let (x?, y?) where x != y: out.append(SpecChange(kind: .changed, label: label, old: x, new: y))
            case let (nil, y?): out.append(SpecChange(kind: .added, label: label, old: "", new: "\(label): \(y)"))
            case let (x?, nil): out.append(SpecChange(kind: .removed, label: label, old: "\(label): \(x)", new: ""))
            default: break
            }
        }

        if let x = a.components, let y = b.components {
            var left = y
            for c in x {
                let label = "Prep: " + c.name
                if let n = left.firstIndex(where: { key($0.name) == key(c.name) }) {
                    let d = left.remove(at: n)
                    if c.lines != d.lines || c.name != d.name {
                        out.append(SpecChange(kind: .changed, label: label, old: c.lines.joined(separator: " / "),
                                              new: d.lines.joined(separator: " / ")))
                    }
                } else {
                    out.append(SpecChange(kind: .removed, label: label, old: label, new: ""))
                }
            }
            for d in left { out.append(SpecChange(kind: .added, label: "Prep: " + d.name, old: "", new: "Prep: " + d.name)) }
        }
        return out
    }

    /// The alert's one-line summary: the first few changes, then "+2 more".
    static func summary(_ changes: [SpecChange], limit: Int = 3) -> String {
        guard !changes.isEmpty else { return "" }
        var s = changes.prefix(limit).map(\.short).joined(separator: " · ")
        if changes.count > limit { s += " · +\(changes.count - limit) more" }
        return s
    }
}

/// A published change from the team feed.
struct TeamChange: Codable, Identifiable, Equatable {
    var id: String
    var drink_id: String
    var drink_name: String
    var version: Int
    var author_name: String
    var note: String
    var changes: [SpecChange]
    var spec: DrinkSpec
    var created_at: String
    var mine: Bool?
    var seen_by_me: Bool?
    var seen_count: Int?
    /// The author's team photo (a public URL), when they've set one.
    var author_photo: String?

    var date: Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: created_at) ?? ISO8601DateFormatter().date(from: created_at) ?? .distantPast
    }
    var summary: String { SpecDiff.summary(changes) }
}

extension HouseDrink {
    /// This drink with a team's spec laid over the book's.
    func applying(_ s: DrinkSpec) -> HouseDrink {
        var d = self
        d.ingredients = s.ingredients
        d.glass = s.glass
        d.ice = s.ice
        d.garnish = s.garnish
        d.steps = s.steps
        if s.steps != steps { d.build = s.steps.joined(separator: ", ") }
        if let m = s.menu { d.menu = m }
        if let b = s.batch { d.batch = b }
        if let c = s.components { d.components = c }
        return d
    }
}

extension HouseBook {
    /// The book as the team has it now: the newest published spec for each drink wins.
    static func effective(with changes: [TeamChange], book: [HouseDrink] = HouseBook.drinks) -> [HouseDrink] {
        var latest: [String: TeamChange] = [:]
        for c in changes where (latest[c.drink_id]?.version ?? 0) < c.version { latest[c.drink_id] = c }
        return book.map { d in latest[d.id].map { d.applying($0.spec) } ?? d }
    }
}

/// Team join codes look like "BDH-7Q2"; people type them any old way.
enum TeamCode {
    static func normalise(_ raw: String) -> String? {
        let s = raw.uppercased().filter { $0.isLetter || $0.isNumber }
        guard s.count == 6, s.allSatisfy(\.isASCII) else { return nil }
        return String(s.prefix(3)) + "-" + String(s.suffix(3))
    }

    /// The link a QR code carries: the iPhone camera opens the app straight to "Join".
    static func link(_ code: String) -> URL { URL(string: "mixology://join/\(code)")! }

    /// Pulls a code out of a scanned or tapped link (mixology://join/BDH-7Q2).
    static func from(url: URL) -> String? {
        guard url.scheme == "mixology", url.host == "join" else { return nil }
        return normalise(url.lastPathComponent)
    }
}
