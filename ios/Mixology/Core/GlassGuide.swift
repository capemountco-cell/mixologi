import Foundation

/// Picks a glass that suits a drink's finished volume and says how full it will be,
/// so a Bar Scan drink is never a sad half-glass or an overflowing one.
enum GlassGuide {
    struct Glass: Hashable {
        var name: String
        /// Brim-full capacity, US fl oz.
        var oz: Double
        /// Served up (no ice in the glass) or over ice.
        var up: Bool
        var keywords: [String]
    }

    enum Ice: String { case none, kingCube = "king cube", cubes, crushed }

    /// Keep in step with GLASSES in backend/mixology-api.
    static let catalog: [Glass] = [
        Glass(name: "Nick & Nora", oz: 5.5, up: true, keywords: ["nick", "nora"]),
        Glass(name: "Coupe", oz: 7, up: true, keywords: ["coupe"]),
        Glass(name: "Martini", oz: 8, up: true, keywords: ["martini", "cocktail glass"]),
        Glass(name: "Flute", oz: 6, up: true, keywords: ["flute", "champagne"]),
        Glass(name: "Rocks", oz: 10, up: false, keywords: ["rocks", "old fashioned", "lowball", "tumbler", "specialty"]),
        Glass(name: "Double rocks", oz: 13, up: false, keywords: ["double rocks", "double old"]),
        Glass(name: "Highball", oz: 11, up: false, keywords: ["highball"]),
        Glass(name: "Collins", oz: 14, up: false, keywords: ["collins", "tall"]),
        Glass(name: "Wine glass", oz: 16, up: false, keywords: ["wine", "spritz", "goblet"]),
        Glass(name: "Copper mug", oz: 16, up: false, keywords: ["mug", "mule"]),
    ]

    /// Where a well-built drink should sit in the glass.
    static let target = 0.82
    static let acceptable = 0.68...0.95

    struct Pick: Equatable {
        var glass: Glass
        var ice: Ice
        /// Finished liquid volume (pours, dilution and any top-up), oz.
        var liquidOz: Double
        /// How full the glass looks, 0...1, ice included.
        var fill: Double

        var percent: Int { Int((min(fill, 1) * 100).rounded()) }

        /// "Collins · 12 oz · 80% full over cubes"
        var label: String {
            let over: String
            switch ice {
            case .none: over = "served up"
            case .kingCube: over = "over a king cube"
            case .cubes: over = "over cubes"
            case .crushed: over = "over crushed ice"
            }
            return "\(glass.name) · \(Fmt.num(glass.oz)) oz · \(percent)% full \(over)"
        }

        /// How the image model should fill the glass.
        var fillPhrase: String {
            let where_: String
            switch fill {
            case ..<0.6: where_ = "a little over half full"
            case ..<0.72: where_ = "about two thirds full"
            case ..<0.86: where_ = "about four fifths full, a finger's width below the rim"
            default: where_ = "nearly full, just below the rim"
            }
            return "\(Oz.label(liquidOz)) of liquid in a \(Fmt.num(glass.oz)) oz \(glass.name.lowercased()), \(where_)"
        }
    }

    static func glass(named name: String) -> Glass? {
        let n = name.lowercased()
        if let exact = catalog.first(where: { $0.name.lowercased() == n }) { return exact }
        // Longest keyword wins, so "double rocks" beats "rocks".
        return catalog.flatMap { g in g.keywords.map { (g, $0) } }
            .filter { n.contains($0.1) }
            .max { $0.1.count < $1.1.count }?.0
    }

    static func ice(_ raw: String?, glass: Glass?) -> Ice {
        let r = (raw ?? "").lowercased()
        if r.contains("crush") || r.contains("pebble") { return .crushed }
        if r.contains("king") || r.contains("large") || r.contains("big") { return .kingCube }
        if r.contains("cube") || r.contains("rocks") || r.contains("ice") && !r.contains("no") { return .cubes }
        if r.contains("none") || r.contains("up") || r.contains("no ice") { return .none }
        return glass?.up == true ? .none : .cubes
    }

    /// Liquid the glass can take once the ice is in.
    static func room(_ g: Glass, _ ice: Ice) -> Double {
        switch ice {
        case .none: return g.oz
        case .kingCube: return max(1, g.oz - 3)
        case .cubes: return g.oz * 0.6
        case .crushed: return g.oz * 0.6
        }
    }

    static let fizzy = ["soda", "tonic", "ginger beer", "ginger ale", "prosecco", "champagne", "cava", "sparkling", "cola",
                        "club", "seltzer", "lemonade", "beer", "cider"]

    static func isFizzy(_ ingredient: String) -> Bool {
        let i = ingredient.lowercased()
        return fizzy.contains { i.contains($0) }
    }

    /// Pours plus melt from shaking or stirring (bubbles are added after, so they don't dilute), plus any top-up.
    static func liquid(_ r: Recipe) -> (base: Double, toppedUp: Bool) {
        let pourSteps = r.steps.filter { $0.kind == .pour }
        let still = pourSteps.filter { !isFizzy($0.ingredient) }.reduce(0) { $0 + $1.oz }
        let bubbles = pourSteps.filter { isFizzy($0.ingredient) }.reduce(0) { $0 + $1.oz }
        let dilution: Double
        if r.steps.contains(where: { $0.kind == .shake || $0.kind == .dryShake }) { dilution = 0.25 }
        else if r.steps.contains(where: { $0.kind == .stir }) { dilution = 0.2 }
        else { dilution = 0.1 }
        let text = r.steps.filter { $0.kind == .action }.map { $0.text.lowercased() }
        let egg = text.contains { $0.contains("egg white") || $0.contains("aquafaba") } ? 1.0 : 0
        let topped = text.contains { $0.contains("top ") || $0.hasPrefix("top") || $0.contains("top with") }
        return (still * (1 + dilution) + bubbles + egg, topped)
    }

    static func evaluate(_ r: Recipe, in g: Glass, ice: Ice) -> Pick {
        let (base, topped) = liquid(r)
        let space = room(g, ice)
        // A top-up fills to the target if there's room for it.
        let oz = topped ? max(base, min(space * target, base + 4)) : base
        let fill = ice == .none ? oz / g.oz : (g.oz - space + oz) / g.oz
        return Pick(glass: g, ice: ice, liquidOz: oz, fill: fill)
    }

    /// Keeps the spec's glass when it fills well, otherwise the glass of the same service (up or iced) that fills closest to target.
    static func recommend(_ r: Recipe) -> Pick {
        let named = glass(named: r.glass)
        let ice = self.ice(r.ice, glass: named)
        let up = ice == .none
        if let named, named.up == up {
            let p = evaluate(r, in: named, ice: ice)
            if acceptable.contains(p.fill) { return p }
        }
        let candidates = catalog.filter { $0.up == up }
        let sparkling = r.steps.contains { $0.text.lowercased().contains("prosecco") || $0.text.lowercased().contains("champagne")
            || $0.ingredient.lowercased().contains("prosecco") || $0.ingredient.lowercased().contains("champagne") }
        return candidates
            .filter { sparkling || $0.name != "Flute" }
            .map { evaluate(r, in: $0, ice: ice) }
            .min { abs($0.fill - target) < abs($1.fill - target) }
            ?? evaluate(r, in: catalog[4], ice: ice)
    }

    /// The recipe with its glass set to the recommendation.
    static func apply(_ r: Recipe) -> Recipe {
        var out = r
        let p = recommend(r)
        out.glass = p.glass.name
        out.ice = p.ice.rawValue
        return out
    }
}
