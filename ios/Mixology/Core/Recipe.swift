import Foundation

/// One step of a drink build. Shake and stir steps are measured by the camera; pours are jiggered
/// (in ounces) and, like ice, strain and garnish, confirmed with a tap.
struct RecipeStep: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, Hashable { case pour, shake, stir, dryShake, action }
    var id = UUID()
    var kind: Kind
    var ingredient: String = ""
    /// Pour volume, stored in ml for older saved recipes; shown and spoken in ounces.
    var ml: Double = 0
    var seconds: Double = 0
    var text: String = ""
    /// How the spec writes the pour ("1.5 oz Licor 43"); optional so older saved recipes still decode.
    var display: String?

    /// Measured by the camera (shakes and stirs). Jigger pours and actions are tapped Done.
    var measured: Bool { technique != nil }

    /// The pour in ounces, to the nearest eighth.
    var oz: Double { Oz.from(ml: ml) }

    var technique: TechniqueSpec? {
        switch kind {
        case .pour: return nil
        case .shake: return TechniqueCatalog.shake.with(TechniqueTargets(seconds: Self.window(seconds, base: 12)))
        case .dryShake: return TechniqueCatalog.shake.with(TechniqueTargets(seconds: Self.window(seconds, base: 8), dryShake: true))
        case .stir: return TechniqueCatalog.stir.with(TechniqueTargets(seconds: Self.window(seconds, base: 25)))
        case .action: return nil
        }
    }

    /// Accept a few seconds either side of the recipe's time.
    static func window(_ s: Double, base: Double) -> ClosedRange<Double> {
        let mid = s > 0 ? s : base
        return max(1, mid - max(2, mid * 0.2))...(mid + max(3, mid * 0.25))
    }

    /// What Hope says to start the step.
    var instruction: String {
        switch kind {
        case .pour:
            if let display { return "Jigger \(display)." }
            return "Jigger \(Oz.label(oz)) of \(ingredient)."
        case .shake: return "Hard shake with ice for \(Fmt.num(seconds > 0 ? seconds : 12)) seconds."
        case .dryShake: return "Dry shake, no ice, for \(Fmt.num(seconds > 0 ? seconds : 8)) seconds."
        case .stir: return "Stir with ice for \(Fmt.num(seconds > 0 ? seconds : 25)) seconds."
        case .action: return text.hasSuffix(".") ? text : text + "."
        }
    }

    var shortLabel: String {
        switch kind {
        case .pour: return display ?? "\(Oz.label(oz)) \(ingredient)"
        case .shake: return "Shake"
        case .dryShake: return "Dry shake"
        case .stir: return "Stir"
        case .action: return text
        }
    }
}

struct Recipe: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var style: String
    var glass: String
    var garnish: String
    var steps: [RecipeStep]
    var custom = false
    /// Bar Scan extras; optional so older saved recipes still decode.
    /// `photo` is a file in DrinkPhotoStore, `look` is how the drink looks (what the photo was rendered from).
    var photo: String?
    /// The same photo kept on the server, so it can be fetched again if the local file is ever lost.
    var photoURL: String?
    var blurb: String?
    var look: String?
    /// Ice in the serving glass ("none", "king cube", "cubes", "crushed").
    var ice: String?
    /// Where the recipe came from; `Recipe.barScanOrigin` for drinks invented from a Bar Scan.
    var origin: String?

    static let barScanOrigin = "barScan"
    /// The built-in classics; their photos are rendered once on the server and shared by everyone.
    static let classicOrigin = "classic"
    var isClassic: Bool { origin == Self.classicOrigin }
    /// Drinks saved by the first Bar Scan build have no origin but do have a `look`, which only Bar Scan writes.
    var isBarScan: Bool { origin == Self.barScanOrigin || (origin == nil && look != nil) }

    var measuredSteps: Int { steps.filter(\.measured).count }
    var totalOz: Double { steps.filter { $0.kind == .pour }.reduce(0) { $0 + $1.oz } }
}

enum RecipeBook {
    private static func pour(_ i: String, _ oz: Double) -> RecipeStep {
        RecipeStep(kind: .pour, ingredient: i, ml: Oz.ml(oz), display: "\(Oz.label(oz)) \(i)")
    }
    private static func act(_ t: String) -> RecipeStep { RecipeStep(kind: .action, text: t) }

    static let classics: [Recipe] = classicSpecs.map { r in
        var r = r
        r.origin = Recipe.classicOrigin
        r.look = classicLooks[r.id]
        r.photoURL = ClassicPhotos.url(for: r.id)
        return r
    }

    private static let classicLooks: [String: String] = [
        "daiquiri": "A pale, cloudy lime-white sour served up in a chilled coupe, a fine layer of tiny bubbles on top, a thin lime wheel on the rim.",
        "margarita": "A pale, cloudy citrus-green sour over fresh ice cubes in a rocks glass with a coarse salt rim on half the glass, a lime wedge on the rim.",
        "whiskeysour": "An amber bourbon sour over ice cubes in a rocks glass, topped with a thick, smooth white egg-white foam dotted with three drops of aromatic bitters.",
        "negroni": "A clear, glowing ruby-red stirred drink over one large clear ice cube in a rocks glass, a wide orange peel expressed and resting on the cube.",
        "manhattan": "A clear, deep reddish-amber stirred drink served up in a chilled coupe, one dark cocktail cherry resting at the bottom.",
        "oldfashioned": "A clear amber bourbon drink over one large clear ice cube in a heavy rocks glass, a wide orange peel resting against the cube.",
        "martini": "A crystal-clear, ice-cold drink served up in a chilled V-shaped martini glass, a thin lemon twist curled on the rim.",
        "gimlet": "A pale, slightly cloudy lime-green sour served up in a chilled coupe, a thin lime wheel on the rim.",
    ]

    private static let classicSpecs: [Recipe] = [
        Recipe(id: "daiquiri", name: "Daiquiri", style: "Shaken · sour", glass: "Coupe", garnish: "Lime wheel", steps: [
            pour("white rum", 2), pour("fresh lime juice", 0.75), pour("simple syrup", 0.5),
            act("Fill the tin with ice"), RecipeStep(kind: .shake, seconds: 12), act("Double strain into a chilled coupe"),
        ]),
        Recipe(id: "margarita", name: "Margarita", style: "Shaken · sour", glass: "Rocks, salted rim", garnish: "Lime wedge", steps: [
            pour("blanco tequila", 2), pour("orange liqueur", 0.75), pour("fresh lime juice", 1),
            act("Fill the tin with ice"), RecipeStep(kind: .shake, seconds: 12), act("Strain over fresh ice"),
        ]),
        Recipe(id: "whiskeysour", name: "Whiskey Sour", style: "Shaken · egg white", glass: "Rocks", garnish: "Bitters dots", steps: [
            pour("bourbon", 2), pour("fresh lemon juice", 0.75), pour("simple syrup", 0.75), act("Add one egg white"),
            RecipeStep(kind: .dryShake, seconds: 8), act("Add ice to the tin"), RecipeStep(kind: .shake, seconds: 12),
            act("Strain over fresh ice"),
        ]),
        Recipe(id: "negroni", name: "Negroni", style: "Stirred · bitter", glass: "Rocks", garnish: "Orange peel", steps: [
            pour("gin", 1), pour("sweet vermouth", 1), pour("Campari", 1),
            act("Fill the mixing glass with ice"), RecipeStep(kind: .stir, seconds: 25), act("Strain over a large cube"),
        ]),
        Recipe(id: "manhattan", name: "Manhattan", style: "Stirred · spirit-forward", glass: "Coupe", garnish: "Cherry", steps: [
            pour("rye whiskey", 2), pour("sweet vermouth", 1), act("Add two dashes of aromatic bitters"),
            act("Fill the mixing glass with ice"), RecipeStep(kind: .stir, seconds: 30), act("Strain into a chilled coupe"),
        ]),
        Recipe(id: "oldfashioned", name: "Old Fashioned", style: "Stirred · spirit-forward", glass: "Rocks", garnish: "Orange peel", steps: [
            pour("bourbon", 2), pour("demerara syrup", 0.25), act("Add two dashes of aromatic bitters"),
            act("Add ice to the mixing glass"), RecipeStep(kind: .stir, seconds: 25), act("Strain over a large cube"),
        ]),
        Recipe(id: "martini", name: "Dry Martini", style: "Stirred · aromatic", glass: "Martini", garnish: "Lemon twist", steps: [
            pour("gin", 2.5), pour("dry vermouth", 0.5), act("Fill the mixing glass with ice"),
            RecipeStep(kind: .stir, seconds: 30), act("Strain into a chilled glass"),
        ]),
        Recipe(id: "gimlet", name: "Gimlet", style: "Shaken · sour", glass: "Coupe", garnish: "Lime wheel", steps: [
            pour("gin", 2), pour("fresh lime juice", 0.75), pour("simple syrup", 0.75),
            act("Fill the tin with ice"), RecipeStep(kind: .shake, seconds: 10), act("Double strain into a coupe"),
        ]),
    ]

    /// Builds a recipe from the AI's structured reply, rejecting anything unsafe or nonsensical.
    static func fromAI(_ json: [String: Any]) -> Recipe? {
        guard let name = (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
              let raw = json["steps"] as? [[String: Any]], !raw.isEmpty else { return nil }
        var steps: [RecipeStep] = []
        for s in raw.prefix(14) {
            guard let k = s["kind"] as? String, let kind = RecipeStep.Kind(rawValue: k) else { continue }
            var step = RecipeStep(kind: kind)
            step.ingredient = String((s["ingredient"] as? String ?? "").prefix(40))
            // Ounces from the server; older replies sent ml.
            let num = { (k: String) in (s[k] as? Double) ?? Double(s[k] as? Int ?? 0) }
            let oz = num("oz") > 0 ? Oz.nearestEighth(num("oz")) : Oz.from(ml: num("ml"))
            step.ml = Oz.ml(min(4, max(0, oz)))
            if kind == .pour, oz > 0, !step.ingredient.isEmpty { step.display = "\(Oz.label(oz)) \(step.ingredient)" }
            step.seconds = min(60, max(0, (s["seconds"] as? Double) ?? Double(s["seconds"] as? Int ?? 0)))
            step.text = String((s["text"] as? String ?? "").prefix(80))
            if kind == .pour && (oz < 0.125 || step.ingredient.isEmpty) { continue }
            if kind == .action && step.text.isEmpty { continue }
            steps.append(step)
        }
        guard steps.contains(where: { $0.measured || $0.kind == .pour }) else { return nil }
        return Recipe(id: "ai-" + UUID().uuidString.prefix(8).lowercased(), name: String(name.prefix(40)),
                      style: String(cleanStyle(json["style"] as? String ?? "House recipe").prefix(40)),
                      glass: String((json["glass"] as? String ?? "").prefix(30)),
                      garnish: String((json["garnish"] as? String ?? "").prefix(40)),
                      steps: steps, custom: true,
                      blurb: (json["blurb"] as? String).map { String($0.prefix(160)) }.flatMap { $0.isEmpty ? nil : $0 },
                      look: (json["look"] as? String).map { String($0.prefix(400)) }.flatMap { $0.isEmpty ? nil : $0 },
                      ice: (json["ice"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(20)) })
    }

    /// The model sometimes writes the style's middle dot as a stray escape: "Shaken b7 citrus fizz".
    static func cleanStyle(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*(\\?u00b7|\bb7\b)\s*"#, with: " · ", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
    }
}

/// Bar measures in ounces.
enum Oz {
    static let mlPerOz = 29.5735
    static func nearestEighth(_ oz: Double) -> Double { (oz * 8).rounded() / 8 }
    static func from(ml: Double) -> Double { nearestEighth(ml / mlPerOz) }
    static func ml(_ oz: Double) -> Double { oz * mlPerOz }
    /// "1.5 oz", ".75 oz", "2 oz", the way a spec writes it.
    static func label(_ oz: Double) -> String {
        var s = String(format: "%.3f", nearestEighth(oz))
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        if s.hasPrefix("0.") { s.removeFirst() }
        return s + " oz"
    }
}
