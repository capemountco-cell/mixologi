import Foundation

/// What goes on the printable cheat sheet: each drink's spec in bar shorthand plus a short memory cue.
enum CheatSheet {

    // MARK: Amounts

    /// Bar shorthand with real fractions: ".75 oz" → "¾ oz", "1 bar spoon (.125 oz)" → "1 bar spoon (⅛ oz)".
    static func pretty(_ amount: String) -> String {
        let pattern = #"(?<![\d.])(\d*\.\d+|\d+)\s*oz\b"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return amount }
        var out = amount
        let ns = amount as NSString
        for m in re.matches(in: amount, range: NSRange(location: 0, length: ns.length)).reversed() {
            let number = ns.substring(with: m.range(at: 1))
            guard let v = Double(number) else { continue }
            out = (out as NSString).replacingCharacters(in: m.range, with: fraction(v) + " oz")
        }
        return out
    }

    /// 1.5 → "1½", 0.25 → "¼"; anything without a neat fraction keeps its decimals.
    static func fraction(_ v: Double) -> String {
        let whole = Int(v.rounded(.down))
        let rest = v - Double(whole)
        let glyphs: [(Double, String)] = [(0, ""), (0.125, "⅛"), (0.25, "¼"), (1.0 / 3.0, "⅓"), (0.5, "½"),
                                          (2.0 / 3.0, "⅔"), (0.75, "¾")]
        guard let g = glyphs.first(where: { abs($0.0 - rest) < 0.01 }) else {
            return String(format: "%g", v)
        }
        if whole == 0 { return g.1.isEmpty ? "0" : g.1 }
        return "\(whole)" + g.1
    }

    /// The amounts of a spec in order, used to tell whether a written cue still matches it.
    static func signature(_ d: HouseDrink) -> [String] {
        d.ingredients.map { pretty($0.amount).lowercased().replacingOccurrences(of: " ", with: "") }
    }

    // MARK: Cues

    private struct Written { var amounts: [String]; var text: String }

    /// Cues written by hand for the house specs. Each is tied to the amounts it describes, so a team
    /// change to the spec drops back to a cue worked out from the new amounts instead of a wrong one.
    private static let written: [String: [Written]] = [
        "black-door": [.init(amounts: ["1½oz", "½oz", "1½oz"],
                             text: "43 and espresso match at 1½, half of rum in the middle. Foam goes 1, ¼, 1.")],
        "morning-stacks": [.init(amounts: ["2½oz", "¼oz", "1barspoon(⅛oz)", "2dashes", "1dash"],
                                 text: "Two and a half, quarter, spoon. Two blue, one bitter.")],
        "phat-mints": [.init(amounts: ["1½oz", "¾oz", "½oz", "1oz", "1oz"],
                             text: "Batch counts down 1½, ¾, ½. Espresso and cream get 1 each.")],
        "la-cliqua": [.init(amounts: ["1oz", "½oz", "¼oz", "1dash", "3oz"],
                            text: "Rémy, grass, lemon: one, half, quarter. A dash of orange, three of Veuve.")],
        "on-wednesdays": [
            .init(amounts: ["1½oz", "1½oz", "1oz", "¾oz", "1½oz", "¼oz"],
                  text: "Rum, coconut and dragon each get 1½. Tea gets 1. Lime ¾ and ginger ¼ make 1."),
            .init(amounts: ["1½oz", "1½oz", "1oz", "¾oz", "1½oz", "1barspoon"],
                  text: "Rum, coconut and dragon each get 1½. Tea gets 1, lime ¾, and a spoon of ginger."),
        ],
        "pomiscuous": [.init(amounts: ["2oz", "½oz", "1oz", "½oz", "¼oz", "1oz"],
                             text: "Yuzu first. Two tequila, one POM. Half flower, half lime, quarter agave.")],
        "emerald-island": [.init(amounts: ["1½oz", "1oz", "largescoop", "1oz", "1oz", "pinch"],
                                 text: "Rum gets 1½. Vanilla and both coconuts get 1. Scoop the green, pinch and sprinkle.")],
        "orange-you-glad": [.init(amounts: ["1¼oz", "½oz", "¼oz", "¾oz", "1barspoon", "2oz", "1oz"],
                                  text: "Ape, coin, Italy: 1¼, ½, ¼. Juice ¾, spoon of jam. Two Cava, one soda.")],
        "smoke-behind-the-door": [.init(amounts: ["1oz", "¾oz", "½oz", "¼oz", "¼oz", "2dashes"],
                                        text: "Count down by quarters: 1, ¾, ½, ¼. Another ¼ of tea, two dashes chocolate.")],
        "blackberry-lemondrop": [
            .init(amounts: ["2oz", "½oz", "1oz", "1oz", "¼oz"],
                  text: "Three in the tin, two on the pick. Two vodka, half Mûre. Lemon and simple one each, a quarter purée."),
            .init(amounts: ["2oz", "½oz", "¾oz", "1oz", "3"],
                  text: "Three in the tin, two on the pick. Two vodka, half Mûre. Lemon ¾, simple 1."),
        ],
        "everything-nice": [.init(amounts: ["2oz", "1oz", "1oz", "3oz"],
                                  text: "Three of soda first. Two gin, then lime and coco get 1 each. Pink rim, peach ring.")],
        "classic-carajillo": [.init(amounts: ["1oz", "1oz"], text: "Even: 1 of 43, 1 of espresso.")],
        "peanut-butter-carajillo": [.init(amounts: ["½oz", "1oz", "¾oz"], text: "Half 43, full espresso, ¾ peanut butter.")],
        "banana-carajillo": [.init(amounts: ["½oz", "1oz", "½oz", "2slices"], text: "Two slices in the tin. Half 43, full espresso, half banana.")],
        "bacon-carajillo": [.init(amounts: ["½oz", "1oz", "½oz"], text: "Half 43, full espresso, half bacon maple.")],
    ]

    /// The memory cue for a drink as the team has it now.
    static func cue(for d: HouseDrink) -> String {
        let sig = signature(d)
        if let hit = written[d.id]?.first(where: { $0.amounts == sig }) { return hit.text }
        return countedCue(d)
    }

    /// Whether `cue(for:)` is a hand-written cue rather than one worked out from the amounts.
    static func hasWrittenCue(_ d: HouseDrink) -> Bool {
        let sig = signature(d)
        return written[d.id]?.contains { $0.amounts == sig } ?? false
    }

    /// A cue worked out from the spec: pours grouped by amount, biggest first, then the dashes and spoons.
    static func countedCue(_ d: HouseDrink) -> String {
        var groups: [(Double, [String])] = []
        var extras: [String] = []
        for i in d.ingredients {
            if let oz = ounces(i.amount) {
                if let k = groups.firstIndex(where: { abs($0.0 - oz) < 0.001 }) { groups[k].1.append(short(i.item)) }
                else { groups.append((oz, [short(i.item)])) }
            } else {
                extras.append("\(pretty(i.amount).lowercased()) \(short(i.item))")
            }
        }
        groups.sort { $0.0 > $1.0 }
        var parts = groups.map { g in
            g.1.count == 1 ? "\(g.1[0]) \(fraction(g.0))" : "\(list(g.1)) \(fraction(g.0)) each"
        }
        parts += extras
        guard !parts.isEmpty else { return d.style }
        var s = parts.joined(separator: ". ")
        s = s.prefix(1).uppercased() + s.dropFirst()
        return s + "."
    }

    /// Ounces in an amount like "1.5 oz", ".25oz" or "0.25 oz"; nil for dashes, spoons, scoops.
    static func ounces(_ amount: String) -> Double? {
        let t = amount.lowercased().replacingOccurrences(of: " ", with: "")
        guard t.hasSuffix("oz") else { return nil }
        return Double(t.dropLast(2))
    }

    private static let dropWords: Set<String> = ["fresh", "mt.", "gay", "the", "a", "monin", "giffard", "grade", "just", "chilled"]

    /// "Mt. Gay Silver Rum" → "silver rum"; keeps it short enough to say in one breath.
    static func short(_ item: String) -> String {
        let words = item.split(separator: " ").map(String.init).filter { !dropWords.contains($0.lowercased()) }
        let kept = words.suffix(2).joined(separator: " ")
        return (kept.isEmpty ? item : kept).lowercased()
    }

    private static func list(_ xs: [String]) -> String {
        switch xs.count {
        case 0: return ""
        case 1: return xs[0]
        default: return xs.dropLast().joined(separator: ", ") + " and " + xs.last!
        }
    }

    // MARK: Method line

    /// "SHAKE · ROCKS · KING CUBE" for the card's top line.
    static func method(_ d: HouseDrink) -> String {
        let how = d.style.components(separatedBy: " · ").first ?? d.style
        let ice = d.ice.lowercased() == "none" ? "up" : d.ice
        return [how, d.glass, ice].filter { !$0.isEmpty }.joined(separator: " · ").uppercased()
    }

    /// Where the drink lands, used by the quick-check panel.
    static func iceGroup(_ d: HouseDrink) -> String {
        switch d.ice.lowercased() {
        case "none", "": return "Up"
        case let s where s.contains("king"): return "King cube"
        case let s where s.contains("crush"): return "Crushed"
        default: return "Rocks"
        }
    }

    /// The ice groups in a fixed order, each with the drinks that use it.
    static func quickCheck(_ drinks: [HouseDrink]) -> [(String, [String])] {
        let order = ["King cube", "Crushed", "Rocks", "Up"]
        return order.compactMap { g in
            let names = drinks.filter { iceGroup($0) == g }.map(\.name)
            return names.isEmpty ? nil : (g, names)
        }
    }

    // MARK: Prep

    /// Every prep recipe the drinks use plus the house syrups, once each, skipping the "purchased" ones.
    static func prep(_ drinks: [HouseDrink]) -> [HouseComponent] {
        var seen = Set<String>()
        var out: [HouseComponent] = []
        for c in drinks.flatMap(\.components) + HouseBook.houseSyrups {
            let lines = c.lines.filter { !$0.lowercased().contains("purchased") }
            guard !lines.isEmpty, c.name != "Components", seen.insert(c.name.lowercased()).inserted else { continue }
            out.append(HouseComponent(name: c.name, lines: lines))
        }
        return out
    }

    // MARK: Flight table

    struct FlightRow: Hashable { var item: String; var cells: [String] }

    /// One row per ingredient across the flight, a dash where a drink doesn't use it, then garnish.
    static func flightTable(_ flight: [HouseDrink]) -> [FlightRow] {
        var items: [String] = []
        for d in flight { for i in d.ingredients where !items.contains(i.item) { items.append(i.item) } }
        var rows = items.map { item in
            FlightRow(item: item, cells: flight.map { d in
                d.ingredients.first { $0.item == item }.map { pretty($0.amount) } ?? "—"
            })
        }
        rows.append(FlightRow(item: "Garnish", cells: flight.map { $0.garnish == "N/A" || $0.garnish.isEmpty ? "—" : $0.garnish }))
        return rows
    }

    /// "Peanut Butter Carajillo" → "Peanut Butter" when every drink in the flight shares the last word.
    static func flightColumn(_ name: String, in flight: [HouseDrink]) -> String {
        guard let last = name.split(separator: " ").last,
              flight.allSatisfy({ $0.name.hasSuffix(" " + last) }) else { return name }
        return String(name.dropLast(last.count + 1))
    }
}
