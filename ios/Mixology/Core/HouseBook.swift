import Foundation

/// One line of a house spec, written exactly as the book has it ("1.5 oz", "Licor 43").
struct HouseIngredient: Hashable, Codable {
    enum Stage: String, Codable { case tin, glassFirst, top }
    var amount: String
    var item: String
    /// Part of the pre-batched bottle (the bracketed lines in the book).
    var batched = false
    var stage: Stage = .tin

    /// Ounces when the amount is a plain oz measure, else nil (dashes, bar spoons, scoops…).
    var ounces: Double? {
        let parts = amount.lowercased().split(separator: " ")
        guard parts.count == 2, parts[1] == "oz", let v = Double(parts[0]) else { return nil }
        return v
    }

    /// A jigger measure (a quarter ounce or more); smaller amounts are dashes and spoons.
    var pourable: Bool { (ounces ?? 0) >= 0.25 }

    var ml: Double { Oz.ml(ounces ?? 0) }

    var line: String { "\(amount) \(item)" }

    /// Where it goes, for the change list: "tin", "batch, tin", "glass first", "top".
    var placement: String {
        let spot: String
        switch stage {
        case .tin: spot = "tin"
        case .glassFirst: spot = "glass first"
        case .top: spot = "top"
        }
        return batched ? "batch, " + spot : spot
    }
}

/// A prep recipe: a syrup, foam, infusion or garnish.
struct HouseComponent: Hashable, Codable, Identifiable {
    var id: String { name }
    var name: String
    var lines: [String]
}

/// How the guided camera session runs a house drink.
enum HouseFlow: Hashable {
    case pours(HouseIngredient.Stage)
    case act(String)
    case dryShake(Double)
    case shake(Double)
    case stir(Double)
}

struct HouseDrink: Identifiable, Hashable {
    var id: String
    var name: String
    /// Short way it's made, used in lists and quizzes ("Stirred · king cube").
    var style: String
    var menu: String
    var blurb = ""
    var batch = ""
    var ingredients: [HouseIngredient]
    var glass: String
    var ice: String
    /// The book's build line, word for word.
    var build: String
    var garnish: String
    /// The build broken into steps to memorise, in order.
    var steps: [String]
    var components: [HouseComponent] = []
    var photo: String?
    var flight: String?
    var flow: [HouseFlow]
    /// A note printed in the book under the spec, e.g. where its menu line and recipe disagree.
    var bookNote = ""

    static func == (a: HouseDrink, b: HouseDrink) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var batchedLines: [HouseIngredient] { ingredients.filter(\.batched) }

    /// The whole spec as Hope reads it aloud.
    var spokenSpec: String {
        let ing = ingredients.map { SpokenAmount.say($0.amount) + " " + $0.item }.joined(separator: ", ")
        var s = "\(name). \(ing). Glass: \(glass). Ice: \(ice). \(build.hasSuffix(".") ? build : build + ".")"
        if !garnish.isEmpty, garnish != "N/A" { s += " Garnish: \(garnish)." }
        return s
    }

    /// A guided build for the camera session: jigger each pour (in the book's ounces), camera on shakes and stirs.
    func recipe() -> Recipe {
        var out: [RecipeStep] = []
        for f in flow {
            switch f {
            case let .pours(stage):
                for i in ingredients where i.stage == stage {
                    if i.pourable {
                        out.append(RecipeStep(kind: .pour, ingredient: i.item, ml: i.ml, display: i.line))
                    } else {
                        out.append(RecipeStep(kind: .action, text: "Add \(i.line)"))
                    }
                }
            case let .act(t): out.append(RecipeStep(kind: .action, text: t))
            case let .dryShake(s): out.append(RecipeStep(kind: .dryShake, seconds: s))
            case let .shake(s): out.append(RecipeStep(kind: .shake, seconds: s))
            case let .stir(s): out.append(RecipeStep(kind: .stir, seconds: s))
            }
        }
        return Recipe(id: "house-" + id, name: name, style: style, glass: glass, garnish: garnish, steps: out)
    }
}

/// Reads bar shorthand the way a bartender says it (".75" → "three quarters of an").
enum SpokenAmount {
    static func say(_ amount: String) -> String {
        let parts = amount.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[1].lowercased() == "oz", let v = Double(parts[0]) else { return amount }
        let words: [Double: String] = [0.125: "an eighth of an ounce", 0.25: "a quarter ounce", 0.5: "half an ounce",
                                       0.75: "three quarters of an ounce", 1: "one ounce", 1.25: "one and a quarter ounces",
                                       1.5: "one and a half ounces", 2: "two ounces", 2.5: "two and a half ounces", 3: "three ounces"]
        return words[v] ?? "\(parts[0]) ounces"
    }
}

/// The Black Door house cocktail book (updated 12.8.26).
enum HouseBook {
    static let title = "The Black Door"
    static let subtitle = "House Cocktail Book"

    private static func i(_ a: String, _ item: String, b: Bool = false, _ stage: HouseIngredient.Stage = .tin) -> HouseIngredient {
        HouseIngredient(amount: a, item: item, batched: b, stage: stage)
    }

    static let houseSyrups: [HouseComponent] = [
        HouseComponent(name: "Simple Syrup", lines: ["Combine equal parts by weight granulated white sugar and very hot water.", "Stir until all sugar is dissolved.", "Good for 1 month."]),
        HouseComponent(name: "Demerara Syrup", lines: ["Combine 2:1 by weight brown sugar and very hot water.", "Stir until all sugar is dissolved.", "Good for one month."]),
        HouseComponent(name: "Aquafaba", lines: ["Combine 1 part aquafaba powder to 15 parts hot water.", "Stir until it is dissolved."]),
    ]

    private static let carajilloComponents: [String: HouseComponent] = [
        "pb": HouseComponent(name: "Reese’s Peanut Butter Syrup", lines: [
            "Make simple syrup (1:1 granulated sugar to hot water by weight, stir until sugar dissolves).",
            "While still hot, combine 75 g of Reese’s Peanut Butter with 100 g hot simple syrup.",
            "Stir until fully incorporated."]),
        "banana": HouseComponent(name: "Bruléed Banana Garnish", lines: [
            "On a heat-proof tray, lay out banana slices (about 5.5 mm thick).",
            "Sprinkle powdered sugar over the slices in small mounds.",
            "Using a torch, brulée the sugar until golden brown.",
            "Insert a pick through the side of each slice and refrigerate."]),
        "bacon": HouseComponent(name: "Bacon Maple Syrup", lines: ["Recipe needed (not yet in the book)."]),
        "bits": HouseComponent(name: "Bacon Bits", lines: ["Purchased."]),
    ]

    static let kingsBlurb = "A flight of Carajillos inspired by Elvis’s famous Peanut Butter, Banana, Bacon Sandwich. Viva Las Vegas!"

    static let drinks: [HouseDrink] = [
        HouseDrink(
            id: "black-door", name: "The Black Door", style: "Dry shake · quick hard shake",
            menu: "Licor 43, Fresh Espresso, Mt. Gay Eclipse Rum, Blackberry Horchata Foam", batch: "2 oz batch",
            ingredients: [i("1.5 oz", "Licor 43", b: true), i(".5 oz", "Mt. Gay Eclipse Rum", b: true), i("1.5 oz", "Fresh Espresso")],
            glass: "Rocks", ice: "King Cube",
            build: "Dry shake, quick hard shake, strain, layer foam, apply stencil, and sprinkle cocoa powder over the top",
            garnish: "Blackberry Horchata Foam and Cocoa Powder stencil",
            steps: ["Licor 43, Eclipse rum and espresso into the tin", "Dry shake", "Add ice, quick hard shake",
                    "Strain over a king cube in a rocks glass", "Layer the blackberry horchata foam",
                    "Apply the stencil, sprinkle cocoa powder over the top"],
            components: [HouseComponent(name: "Blackberry Horchata Foam", lines: [
                "1 oz Licor 43 Horchata", ".25 oz Giffard Mure", "1 oz Aquafaba",
                "Combine in a small mixing tin and use the coffee blender to whip until creamy and frothy."])],
            photo: "drink-black-door",
            flow: [.pours(.tin), .dryShake(6), .act("Add ice to the tin"), .shake(6),
                   .act("Strain over a king cube in a rocks glass"), .act("Layer the blackberry horchata foam"),
                   .act("Apply the stencil and sprinkle cocoa powder")]),

        HouseDrink(
            id: "morning-stacks", name: "Morning Stacks", style: "Stirred · king cube",
            menu: "Bacon Infused Horse Soldier Bourbon, Maple Syrup, Blueberry",
            ingredients: [i("2.5 oz", "Bacon-Fat-Washed Horse Soldier Bourbon"), i(".25 oz", "Grade A Dark Maple Syrup"),
                          i("1 bar spoon (.125 oz)", "Monin Blueberry Syrup"), i("2 dashes", "Blueberry Extract"),
                          i("1 dash", "Angostura Bitters")],
            glass: "Rocks Glass", ice: "King Cube", build: "Stir, strain",
            garnish: "Mini pancake picked, drizzle of maple over pancake",
            steps: ["Bourbon, maple, blueberry syrup, extract and bitters into the mixing glass", "Add ice and stir",
                    "Strain over a king cube in a rocks glass", "Pick a mini pancake, drizzle maple over it"],
            components: [HouseComponent(name: "Bacon Washed Horse Soldier Bourbon", lines: [
                "With bacon fat: incorporate 3 oz of liquid bacon fat with 1 liter of bourbon. Stir and let it sit for an hour. Freeze, and strain with cheesecloth. Keep refrigerated.",
                "With precooked bacon: incorporate 25 g precooked bacon with 1 liter of bourbon. Let it sit out for an hour. Freeze, and strain. Keep refrigerated."])],
            photo: "drink-morning-stacks",
            flow: [.pours(.tin), .act("Fill the mixing glass with ice"), .stir(25),
                   .act("Strain over a king cube in a rocks glass"), .act("Garnish: mini pancake on a pick, drizzle maple over it")]),

        HouseDrink(
            id: "phat-mints", name: "Phat Mints", style: "Hard shake · double strain",
            menu: "Skyy Vodka, Fresh Espresso, Chocolate & Mint Liqueur, Cream", batch: "3 oz batch",
            ingredients: [i("1.5 oz", "Skyy Vodka", b: true), i(".75 oz", "Chocolate Liqueur", b: true),
                          i(".5 oz", "Green Crème De Menthe", b: true), i("1 oz", "Fresh Espresso"), i("1 oz", "Heavy Cream")],
            glass: "Chilled coupe", ice: "None", build: "Hard shake, double strain",
            garnish: "Picked fudge cookie, mint sprig",
            steps: ["Batch, espresso and cream into the tin", "Add ice, hard shake", "Double strain into a chilled coupe",
                    "Garnish with a picked fudge cookie and a mint sprig"],
            components: [HouseComponent(name: "Components", lines: ["All components are purchased."])],
            photo: "drink-phat-mints",
            flow: [.pours(.tin), .act("Add ice to the tin"), .shake(12), .act("Double strain into a chilled coupe"),
                   .act("Garnish with a picked fudge cookie and a mint sprig")],
            bookNote: "The book lists a 3 oz batch; the batched spirits add up to 2.75 oz."),

        HouseDrink(
            id: "la-cliqua", name: "La Cliqua", style: "Quick shake · topped with Champagne",
            menu: "Remy Martin 1738 Cognac, Lemongrass Tea Syrup, Fresh Lemon, Veuve Clicquot Champagne, Orange Bitters",
            ingredients: [i("1 oz", "Remy Martin 1738 Cognac"), i(".5 oz", "Lemongrass Syrup"), i(".25 oz", "Fresh Lemon Juice"),
                          i("1 dash", "Orange Bitters"), i("3 oz", "Veuve Clicquot Yellow Label", .top)],
            glass: "Chilled flute", ice: "None",
            build: "Quick shake, fine strain, gently top with Veuve, gently stir to incorporate",
            garnish: "Orange peel expressed, discarded",
            steps: ["Cognac, lemongrass syrup, lemon and bitters into the tin", "Add ice, quick shake",
                    "Fine strain into a chilled flute", "Gently top with 3 oz Veuve", "Gently stir to incorporate",
                    "Express an orange peel and discard it"],
            components: [HouseComponent(name: "Lemongrass Tea Syrup", lines: [
                "Steep 1 part chopped lemongrass in 50 parts hot water for 10 minutes.",
                "Strain the lemongrass off and bring the tea back to a boil.", "Remove from heat.",
                "Combine equal parts by weight lemongrass tea and white sugar.", "Stir until the sugar is fully dissolved.",
                "Store for a month."])],
            photo: "drink-la-cliqua",
            flow: [.pours(.tin), .act("Add ice to the tin"), .shake(6), .act("Fine strain into a chilled flute"),
                   .pours(.top), .act("Gently stir to incorporate"), .act("Express an orange peel and discard it")]),

        HouseDrink(
            id: "on-wednesdays", name: "On Wednesdays", style: "Short hard shake · dirty dump",
            menu: "Mt. Gay Silver Rum, Coconut, Hibiscus Tea, Fresh Lime, Ginger, Dragon Fruit",
            ingredients: [i("1.5 oz", "Mt. Gay Silver Rum"), i("1.5 oz", "Coconut Cream"), i("1 oz", "JUST Chilled Hibiscus Berry Tea"),
                          i(".75 oz", "Fresh Lime"), i("1.5 oz", "Monin Dragon Fruit Syrup"), i("1 bar spoon", "Ginger Juice")],
            glass: "Collins Glass", ice: "Crushed",
            build: "Short hard shake, dirty dump. Top up with crushed ice.",
            garnish: "Dragon Fruit Slice + Half Hibiscus Sugar Rim",
            steps: ["Half-rim a Collins glass with hibiscus sugar", "Everything into the tin", "Add crushed ice, short hard shake",
                    "Dirty dump into the glass", "Top up with crushed ice", "Garnish with a dragon fruit slice"],
            components: [
                HouseComponent(name: "Coconut Cream", lines: ["Purchased."]),
                HouseComponent(name: "Hibiscus Berry Tea", lines: ["Purchased."]),
                HouseComponent(name: "Ginger Juice", lines: ["Purchased."]),
                HouseComponent(name: "Dried Dragon Fruit", lines: ["Purchased."]),
                HouseComponent(name: "Hibiscus Sugar", lines: ["Blend equal parts dried hibiscus flowers and granulated white sugar until mostly smooth.", "Use a fine strainer to sift off large pieces."]),
            ],
            photo: "drink-on-wednesdays",
            flow: [.act("Half-rim a Collins glass with hibiscus sugar"), .pours(.tin), .act("Add crushed ice to the tin"),
                   .shake(6), .act("Dirty dump into the Collins glass"), .act("Top up with crushed ice"),
                   .act("Garnish with a dragon fruit slice")],
            bookNote: "The menu line says coconut milk; the recipe says coconut cream."),

        HouseDrink(
            id: "pomiscuous", name: "Pomiscuous", style: "Shaken · strained over Fever-Tree",
            menu: "Pantalones Blanco Tequila, Pomegranate Juice, Elderflower Liqueur, Fresh Lime, Agave, Yuzu Lime Fever Tree",
            batch: "2.5 oz batch",
            ingredients: [i("2 oz", "Pantalones Blanco Tequila", b: true), i(".5 oz", "St. Germaine Elderflower Liqueur", b: true),
                          i("1 oz", "POM Juice"), i(".5 oz", "Lime"), i(".25 oz", "Agave"), i("1 oz", "Fever Tree Yuzu Lime", .glassFirst)],
            glass: "Collins", ice: "Rocks",
            build: "Pour about 2.5 oz of Yuzu Lime Fever Tree in glass, shake/strain all other ingredients into glass, add ice.",
            garnish: "Mint bouquet, pom seeds, lime wheel",
            steps: ["Fever Tree Yuzu Lime into the Collins glass first", "Batch, POM, lime and agave into the tin",
                    "Add ice and shake", "Strain into the glass", "Add ice", "Mint bouquet, pom seeds, lime wheel"],
            components: [HouseComponent(name: "Components", lines: ["All components are purchased."])],
            photo: "drink-pomiscuous",
            flow: [.pours(.glassFirst), .pours(.tin), .act("Add ice to the tin"), .shake(10), .act("Strain into the Collins glass"),
                   .act("Add ice"), .act("Garnish: mint bouquet, pom seeds, lime wheel")],
            bookNote: "The ingredients list 1 oz Yuzu Lime Fever Tree; the build says about 2.5 oz."),

        HouseDrink(
            id: "emerald-island", name: "Emerald Island", style: "Shake · double strain over rocks",
            menu: "Mt. Gay Silver Rum, Matcha, Pandan Leaf Syrup, Coconut, Toasted Sesame",
            ingredients: [i("1.5 oz", "Mt. Gay Silver Rum"), i("1 oz", "Vanilla Syrup"), i("Large scoop", "Matcha Powder"),
                          i("1 oz", "Coco Real"), i("1 oz", "Coconut Milk"), i("Pinch", "Toasted Sesame")],
            glass: "Rocks", ice: "Rocks", build: "Shake, double strain", garnish: "Sprinkle Toasted Sesame",
            steps: ["Rum, vanilla, matcha, Coco Real, coconut milk and sesame into the tin", "Add ice and shake",
                    "Double strain over fresh rocks", "Sprinkle toasted sesame"],
            components: [HouseComponent(name: "Components", lines: ["All components are purchased."])],
            photo: "drink-emerald-island",
            flow: [.pours(.tin), .act("Add ice to the tin"), .shake(12), .act("Double strain over fresh ice in a rocks glass"),
                   .act("Sprinkle toasted sesame")],
            bookNote: "The menu line says pandan leaf syrup; the recipe says vanilla syrup."),

        HouseDrink(
            id: "orange-you-glad", name: "Orange You Glad", style: "Built in the glass · topped sparkling",
            menu: "Aperol Aperitivo, Cointreau, Italicus Rosolio de Bergamotto, Fresh Orange, Sparkling Cava", batch: "2 oz batch",
            ingredients: [i("1.25 oz", "Aperol", b: true), i(".5 oz", "Cointreau", b: true), i(".25 oz", "Italicus", b: true),
                          i(".75 oz", "Fresh Orange Juice"), i("1 barspoon", "Orange Marmalade"),
                          i("2 oz", "Cava", .top), i("1 oz", "Soda", .top)],
            glass: "Wine Glass", ice: "Rocks",
            build: "Combine all flat ingredients in glass. Stir to incorporate. Add sparkling ingredients. Gently stir. Add ice.",
            garnish: "Orange Creamsicle Foam",
            steps: ["Batch, orange juice and marmalade straight into the wine glass", "Stir to incorporate",
                    "Add the Cava and soda", "Gently stir", "Add ice", "Top with orange creamsicle foam"],
            components: [HouseComponent(name: "Orange Creamsicle Foam", lines: [
                "2 oz Fresh Orange Juice", "3 oz Vanilla Syrup", "4 oz Heavy Cream", "2 oz Whole Milk", "1 Whole Orange Zest", "Pinch Salt",
                "Combine in a vessel and use the coffee blender to whip until creamy and frothy. Good for 1 day."])],
            photo: "drink-orange-you-glad",
            flow: [.pours(.tin), .act("Stir to incorporate"), .pours(.top), .act("Gently stir"), .act("Add ice"),
                   .act("Top with orange creamsicle foam")]),

        HouseDrink(
            id: "smoke-behind-the-door", name: "Smoke Behind the Door", style: "Stirred · smoked table side",
            menu: "Derrumbes Durango Mezcal, Ron del Barrilito 3 Star Rum, Amaro Nonino, Bénédictine, Black Tea Syrup, Chocolate Bitters",
            batch: "2.5 oz batch",
            ingredients: [i("1 oz", "Derrumbes Durango Mezcal", b: true), i(".75 oz", "Ron Del Barrilito 3 Star Rum", b: true),
                          i(".5 oz", "Amaro Nonino", b: true), i(".25 oz", "Bénédictine", b: true),
                          i(".25 oz", "Black-Tea Syrup"), i("2 dashes", "Chocolate Bitters")],
            glass: "Rocks", ice: "King Cube", build: "Stir, strain over large cube.",
            garnish: "Smoke with cherry wood table side",
            steps: ["Batch, black-tea syrup and chocolate bitters into the mixing glass", "Add ice and stir",
                    "Strain over a king cube", "Smoke with cherry wood at the table"],
            components: [HouseComponent(name: "Black Tea Syrup", lines: [
                "Steep 1 part black tea with 50 parts hot water for 5 minutes.", "Strain the tea off.",
                "Bring back to a boil, then remove from heat.", "Combine equal parts tea with white granulated sugar and stir until dissolved."])],
            photo: "drink-smoke-behind-the-door",
            flow: [.pours(.tin), .act("Fill the mixing glass with ice"), .stir(25), .act("Strain over a king cube"),
                   .act("Smoke with cherry wood table side")]),

        HouseDrink(
            id: "classic-carajillo", name: "Classic Carajillo", style: "Dry shake · wet shake · fine strain",
            menu: "Licor 43, Fresh Espresso", blurb: kingsBlurb,
            ingredients: [i("1 oz", "Licor 43"), i("1 oz", "Fresh Espresso")],
            glass: "Specialty Glass", ice: "Rocks", build: "Dry shake, wet shake, fine strain", garnish: "N/A",
            steps: ["Licor 43 and espresso into the tin", "Dry shake", "Add ice, wet shake", "Fine strain over rocks in the specialty glass"],
            photo: "drink-classic-carajillo", flight: "The King’s Carajillo",
            flow: [.pours(.tin), .dryShake(6), .act("Add ice to the tin"), .shake(10), .act("Fine strain over rocks in the specialty glass")]),

        HouseDrink(
            id: "peanut-butter-carajillo", name: "Peanut Butter Carajillo", style: "Dry shake · wet shake · fine strain",
            menu: "Licor 43, Fresh Espresso, Reese’s Peanut Butter Syrup", blurb: kingsBlurb,
            ingredients: [i(".5 oz", "Licor 43"), i("1 oz", "Fresh Espresso"), i(".75 oz", "Reese’s Peanut Butter Syrup")],
            glass: "Specialty Glass", ice: "Rocks", build: "Dry shake, wet shake, fine strain", garnish: "Cocoa Powder Dust",
            steps: ["Licor 43, espresso and peanut butter syrup into the tin", "Dry shake", "Add ice, wet shake",
                    "Fine strain over rocks in the specialty glass", "Dust with cocoa powder"],
            components: [carajilloComponents["pb"]!],
            photo: "drink-peanut-butter-carajillo", flight: "The King’s Carajillo",
            flow: [.pours(.tin), .dryShake(6), .act("Add ice to the tin"), .shake(10),
                   .act("Fine strain over rocks in the specialty glass"), .act("Dust with cocoa powder")]),

        HouseDrink(
            id: "banana-carajillo", name: "Banana Carajillo", style: "Muddle · dry shake · wet shake",
            menu: "Licor 43, Fresh Espresso, Crème De Banana, Banana", blurb: kingsBlurb,
            ingredients: [i(".5 oz", "Licor 43"), i("1 oz", "Fresh Espresso"), i(".5 oz", "Crème De Banana"),
                          i("2 slices", "Banana, muddled")],
            glass: "Specialty Glass", ice: "Rocks", build: "Muddle banana, dry shake, wet shake, fine strain",
            garnish: "Bruléed Banana Slices",
            steps: ["Muddle 2 banana slices in the tin", "Licor 43, espresso and crème de banana in", "Dry shake",
                    "Add ice, wet shake", "Fine strain over rocks in the specialty glass", "Brulée banana slice on a pick"],
            components: [carajilloComponents["banana"]!],
            photo: "drink-banana-carajillo", flight: "The King’s Carajillo",
            flow: [.act("Muddle 2 banana slices in the tin"), .pours(.tin), .dryShake(6), .act("Add ice to the tin"), .shake(10),
                   .act("Fine strain over rocks in the specialty glass"), .act("Garnish with a bruléed banana slice")]),

        HouseDrink(
            id: "bacon-carajillo", name: "Bacon Carajillo", style: "Dry shake · wet shake · fine strain",
            menu: "Licor 43, Fresh Espresso, Bacon Maple Syrup", blurb: kingsBlurb,
            ingredients: [i(".5 oz", "Licor 43"), i("1 oz", "Fresh Espresso"), i(".5 oz", "Bacon Maple Syrup")],
            glass: "Specialty Glass", ice: "Rocks", build: "Dry shake, wet shake, fine strain", garnish: "Bacon Bit Sprinkle",
            steps: ["Licor 43, espresso and bacon maple syrup into the tin", "Dry shake", "Add ice, wet shake",
                    "Fine strain over rocks in the specialty glass", "Sprinkle bacon bits"],
            components: [carajilloComponents["bacon"]!, carajilloComponents["bits"]!],
            photo: "drink-bacon-carajillo", flight: "The King’s Carajillo",
            flow: [.pours(.tin), .dryShake(6), .act("Add ice to the tin"), .shake(10),
                   .act("Fine strain over rocks in the specialty glass"), .act("Sprinkle bacon bits")]),

        HouseDrink(
            id: "blackberry-lemondrop", name: "Black Berry Lemondrop", style: "Muddle · shake · fine strain",
            menu: "Skyy Vodka, Giffard Mure, Lemon, Blackberry", batch: "2.5 oz batch",
            ingredients: [i("2 oz", "Skyy Vodka", b: true), i(".5 oz", "Giffard Mure", b: true), i(".75 oz", "Lemon"),
                          i("1 oz", "Simple Syrup"), i("3", "Muddled Blackberries")],
            glass: "Martini", ice: "None", build: "Muddle blackberries, build and shake cocktail, fine strain into glass",
            garnish: "2 picked blackberries and lemon slice on pick. Black Sugar half rim",
            steps: ["Black sugar half rim on the martini glass", "Muddle 3 blackberries in the tin", "Batch, lemon and simple syrup in",
                    "Add ice and shake", "Fine strain into the glass", "2 picked blackberries and a lemon slice on a pick"],
            components: [HouseComponent(name: "Black Sugar", lines: ["Purchased."])],
            photo: "drink-blackberry-lemondrop",
            flow: [.act("Black sugar half rim on the martini glass"), .act("Muddle 3 blackberries in the tin"), .pours(.tin),
                   .act("Add ice to the tin"), .shake(12), .act("Fine strain into the martini glass"),
                   .act("Garnish: 2 picked blackberries and a lemon slice on a pick")]),

        HouseDrink(
            id: "everything-nice", name: "Everything Nice", style: "Shaken over soda · crushed ice",
            menu: "Lyre’s Pink Gin, Coconut, Lime, Soda",
            ingredients: [i("2 oz", "Lyre’s Pink Gin"), i("1 oz", "Lime"), i("1 oz", "Coco Real"), i("3 oz", "Soda Water", .glassFirst)],
            glass: "Collins", ice: "Crushed",
            build: "Pour 3 oz of soda in glass. Shake and strain other ingredients into glass. Top with crushed ice.",
            garnish: "Pink Sugar Rim, Peach ring",
            steps: ["Pink sugar rim on the Collins glass", "3 oz soda into the glass first", "Gin, lime and Coco Real into the tin",
                    "Add ice and shake", "Strain into the glass", "Top with crushed ice", "Peach ring"],
            components: [HouseComponent(name: "Components", lines: ["All components are purchased."])],
            photo: "drink-everything-nice",
            flow: [.act("Pink sugar rim on the Collins glass"), .pours(.glassFirst), .pours(.tin), .act("Add ice to the tin"), .shake(10),
                   .act("Strain into the Collins glass"), .act("Top with crushed ice"), .act("Garnish with a peach ring")],
            bookNote: "The summary lists rocks ice; the recipe specifies crushed ice."),
    ]

    static func drink(_ id: String) -> HouseDrink? { drinks.first { $0.id == id } }
}

extension HouseIngredient {
    private enum LenientKeys: String, CodingKey { case amount, item, batched, stage }

    /// Server-written specs may leave out `batched` and `stage`; they default to an unbatched tin pour.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKeys.self)
        self.init(amount: try c.decode(String.self, forKey: .amount),
                  item: try c.decode(String.self, forKey: .item),
                  batched: try c.decodeIfPresent(Bool.self, forKey: .batched) ?? false,
                  stage: try c.decodeIfPresent(Stage.self, forKey: .stage) ?? .tin)
    }
}
