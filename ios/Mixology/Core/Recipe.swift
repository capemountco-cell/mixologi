import Foundation

/// One step of a drink build. Pour, shake and stir steps are measured by the camera;
/// the rest (ice, strain, garnish) are confirmed with a tap.
struct RecipeStep: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, Hashable { case pour, shake, stir, dryShake, action }
    var id = UUID()
    var kind: Kind
    var ingredient: String = ""
    var ml: Double = 0
    var seconds: Double = 0
    var text: String = ""
    /// How the spec writes the pour ("1.5 oz Licor 43"); optional so older saved recipes still decode.
    var display: String?

    var measured: Bool { kind != .action }

    var technique: TechniqueSpec? {
        switch kind {
        case .pour: return TechniqueCatalog.pour.with(TechniqueTargets(ml: ml))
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
            if let display { return "Free pour \(display) (\(Fmt.num(ml)) ml)." }
            return "Free pour \(Fmt.num(ml)) ml of \(ingredient)."
        case .shake: return "Hard shake with ice for \(Fmt.num(seconds > 0 ? seconds : 12)) seconds."
        case .dryShake: return "Dry shake, no ice, for \(Fmt.num(seconds > 0 ? seconds : 8)) seconds."
        case .stir: return "Stir with ice for \(Fmt.num(seconds > 0 ? seconds : 25)) seconds."
        case .action: return text.hasSuffix(".") ? text : text + "."
        }
    }

    var shortLabel: String {
        switch kind {
        case .pour: return display ?? "\(Fmt.num(ml)) ml \(ingredient)"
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

    var measuredSteps: Int { steps.filter(\.measured).count }
    var totalMl: Double { steps.filter { $0.kind == .pour }.reduce(0) { $0 + $1.ml } }
}

enum RecipeBook {
    private static func pour(_ i: String, _ ml: Double) -> RecipeStep { RecipeStep(kind: .pour, ingredient: i, ml: ml) }
    private static func act(_ t: String) -> RecipeStep { RecipeStep(kind: .action, text: t) }

    static let classics: [Recipe] = [
        Recipe(id: "daiquiri", name: "Daiquiri", style: "Shaken · sour", glass: "Coupe", garnish: "Lime wheel", steps: [
            pour("white rum", 60), pour("fresh lime juice", 22), pour("simple syrup", 15),
            act("Fill the tin with ice"), RecipeStep(kind: .shake, seconds: 12), act("Double strain into a chilled coupe"),
        ]),
        Recipe(id: "margarita", name: "Margarita", style: "Shaken · sour", glass: "Rocks, salted rim", garnish: "Lime wedge", steps: [
            pour("blanco tequila", 50), pour("orange liqueur", 20), pour("fresh lime juice", 25),
            act("Fill the tin with ice"), RecipeStep(kind: .shake, seconds: 12), act("Strain over fresh ice"),
        ]),
        Recipe(id: "whiskeysour", name: "Whiskey Sour", style: "Shaken · egg white", glass: "Rocks", garnish: "Bitters dots", steps: [
            pour("bourbon", 60), pour("fresh lemon juice", 25), pour("simple syrup", 20), act("Add one egg white"),
            RecipeStep(kind: .dryShake, seconds: 8), act("Add ice to the tin"), RecipeStep(kind: .shake, seconds: 12),
            act("Strain over fresh ice"),
        ]),
        Recipe(id: "negroni", name: "Negroni", style: "Stirred · bitter", glass: "Rocks", garnish: "Orange peel", steps: [
            pour("gin", 30), pour("sweet vermouth", 30), pour("Campari", 30),
            act("Fill the mixing glass with ice"), RecipeStep(kind: .stir, seconds: 25), act("Strain over a large cube"),
        ]),
        Recipe(id: "manhattan", name: "Manhattan", style: "Stirred · spirit-forward", glass: "Coupe", garnish: "Cherry", steps: [
            pour("rye whiskey", 60), pour("sweet vermouth", 30), act("Add two dashes of aromatic bitters"),
            act("Fill the mixing glass with ice"), RecipeStep(kind: .stir, seconds: 30), act("Strain into a chilled coupe"),
        ]),
        Recipe(id: "oldfashioned", name: "Old Fashioned", style: "Stirred · spirit-forward", glass: "Rocks", garnish: "Orange peel", steps: [
            pour("bourbon", 60), pour("demerara syrup", 7.5), act("Add two dashes of aromatic bitters"),
            act("Add ice to the mixing glass"), RecipeStep(kind: .stir, seconds: 25), act("Strain over a large cube"),
        ]),
        Recipe(id: "martini", name: "Dry Martini", style: "Stirred · aromatic", glass: "Martini", garnish: "Lemon twist", steps: [
            pour("gin", 60), pour("dry vermouth", 15), act("Fill the mixing glass with ice"),
            RecipeStep(kind: .stir, seconds: 30), act("Strain into a chilled glass"),
        ]),
        Recipe(id: "gimlet", name: "Gimlet", style: "Shaken · sour", glass: "Coupe", garnish: "Lime wheel", steps: [
            pour("gin", 60), pour("fresh lime juice", 22), pour("simple syrup", 15),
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
            step.ml = min(120, max(0, (s["ml"] as? Double) ?? Double(s["ml"] as? Int ?? 0)))
            step.seconds = min(60, max(0, (s["seconds"] as? Double) ?? Double(s["seconds"] as? Int ?? 0)))
            step.text = String((s["text"] as? String ?? "").prefix(80))
            if kind == .pour && (step.ml < 2 || step.ingredient.isEmpty) { continue }
            if kind == .action && step.text.isEmpty { continue }
            steps.append(step)
        }
        guard steps.contains(where: \.measured) else { return nil }
        return Recipe(id: "ai-" + UUID().uuidString.prefix(8).lowercased(), name: String(name.prefix(40)),
                      style: String((json["style"] as? String ?? "House recipe").prefix(40)),
                      glass: String((json["glass"] as? String ?? "").prefix(30)),
                      garnish: String((json["garnish"] as? String ?? "").prefix(40)),
                      steps: steps, custom: true)
    }
}
