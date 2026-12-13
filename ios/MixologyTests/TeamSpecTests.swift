import XCTest
@testable import Mixology

final class TeamSpecTests: XCTestCase {
    private var blackDoor: HouseDrink { HouseBook.drink("black-door")! }

    func testNoChangeMeansNoDiff() {
        XCTAssertEqual(SpecDiff.changes(from: DrinkSpec(blackDoor), to: DrinkSpec(blackDoor)), [])
    }

    func testBlankEditorRowsAreNotChanges() {
        var s = DrinkSpec(blackDoor)
        s.ingredients.append(HouseIngredient(amount: " ", item: "  "))
        s.steps.append("")
        s.glass += "  "
        XCTAssertEqual(SpecDiff.changes(from: DrinkSpec(blackDoor), to: s), [])
    }

    func testAmountChangeIsOneItemisedChange() {
        var s = DrinkSpec(blackDoor)
        let i = s.ingredients.firstIndex { $0.item == "Fresh Espresso" }!
        s.ingredients[i].amount = "1 oz"
        let c = SpecDiff.changes(from: DrinkSpec(blackDoor), to: s)
        XCTAssertEqual(c, [SpecChange(kind: .changed, label: "Fresh Espresso", old: "1.5 oz", new: "1 oz")])
        XCTAssertEqual(c[0].short, "Fresh Espresso 1.5 oz → 1 oz")
    }

    func testReorderingIngredientsIsNotAChange() {
        var s = DrinkSpec(blackDoor)
        s.ingredients.reverse()
        XCTAssertEqual(SpecDiff.changes(from: DrinkSpec(blackDoor), to: s), [])
    }

    func testAddRemoveServeAndSteps() {
        var s = DrinkSpec(blackDoor)
        s.ingredients.removeAll { $0.item == "Mt. Gay Eclipse Rum" }
        s.ingredients.append(HouseIngredient(amount: ".25 oz", item: "Giffard Mûre"))
        s.glass = "Coupe"
        s.steps[2] = "Add ice, hard shake for 8 seconds"
        s.steps.removeLast()
        let c = SpecDiff.changes(from: DrinkSpec(blackDoor), to: s)
        XCTAssertTrue(c.contains(SpecChange(kind: .removed, label: "Mt. Gay Eclipse Rum", old: ".5 oz Mt. Gay Eclipse Rum", new: "")))
        XCTAssertTrue(c.contains(SpecChange(kind: .added, label: "Giffard Mûre", old: "", new: ".25 oz Giffard Mûre")))
        XCTAssertTrue(c.contains(SpecChange(kind: .changed, label: "Glass", old: "Rocks", new: "Coupe")))
        XCTAssertTrue(c.contains { $0.label == "Step 3" && $0.kind == .changed && $0.new == "Add ice, hard shake for 8 seconds" })
        XCTAssertTrue(c.contains { $0.label == "Step 6" && $0.kind == .removed })
        XCTAssertEqual(c.count, 5)
    }

    func testMenuBatchPrepAndPlacementAreChanges() {
        var s = DrinkSpec(blackDoor)
        s.menu = "Licor 43, Espresso"
        s.batch = "2.5 oz batch"
        s.components?[0].lines.append("Good for 1 day.")
        let i = s.ingredients.firstIndex { $0.item == "Fresh Espresso" }!
        s.ingredients[i].stage = .top
        let c = SpecDiff.changes(from: DrinkSpec(blackDoor), to: s)
        XCTAssertTrue(c.contains { $0.label == "Menu" && $0.kind == .changed })
        XCTAssertTrue(c.contains(SpecChange(kind: .changed, label: "Batch", old: "2 oz batch", new: "2.5 oz batch")))
        XCTAssertTrue(c.contains(SpecChange(kind: .changed, label: "Fresh Espresso", old: "tin", new: "top")))
        XCTAssertTrue(c.contains { $0.label == "Prep: Blackberry Horchata Foam" && $0.kind == .changed })
        XCTAssertEqual(c.count, 4)
        let d = blackDoor.applying(s)
        XCTAssertEqual(d.menu, "Licor 43, Espresso")
        XCTAssertEqual(d.batch, "2.5 oz batch")
        XCTAssertEqual(d.components[0].lines.last, "Good for 1 day.")
    }

    func testOlderSpecWithoutNewFieldsKeepsTheBook() throws {
        let json = #"{"ingredients":[],"glass":"Coupe","ice":"None","garnish":"","steps":["Shake"]}"#
        let s = try JSONDecoder().decode(DrinkSpec.self, from: Data(json.utf8))
        XCTAssertNil(s.menu)
        let d = blackDoor.applying(s)
        XCTAssertEqual(d.menu, blackDoor.menu)
        XCTAssertEqual(d.components, blackDoor.components)
        XCTAssertFalse(SpecDiff.changes(from: s, to: s).contains { $0.label == "Menu" })
    }

    func testSummaryCapsAtThree() {
        let c = (1...5).map { SpecChange(kind: .changed, label: "Step \($0)", old: "a", new: "b") }
        XCTAssertEqual(SpecDiff.summary(c), "Step 1 a → b · Step 2 a → b · Step 3 a → b · +2 more")
    }

    func testEffectiveBookUsesNewestVersionPerDrink() {
        var v2 = DrinkSpec(blackDoor); v2.glass = "Coupe"
        var v3 = DrinkSpec(blackDoor); v3.glass = "Nick & Nora"
        func change(_ v: Int, _ s: DrinkSpec) -> TeamChange {
            TeamChange(id: "c\(v)", drink_id: "black-door", drink_name: "The Black Door", version: v, author_name: "M",
                       note: "", changes: [], spec: s, created_at: "2026-12-09T05:00:00Z")
        }
        let book = HouseBook.effective(with: [change(2, v2), change(3, v3)])
        XCTAssertEqual(book.first { $0.id == "black-door" }?.glass, "Nick & Nora")
        XCTAssertEqual(book.count, HouseBook.drinks.count)
        XCTAssertEqual(book.first { $0.id == "phat-mints" }?.glass, HouseBook.drink("phat-mints")?.glass)
        // Order of arrival doesn't matter.
        XCTAssertEqual(HouseBook.effective(with: [change(3, v3), change(2, v2)]).first { $0.id == "black-door" }?.glass, "Nick & Nora")
    }

    func testChangeDecodesFromServerJSON() throws {
        let spec = String(data: try JSONEncoder().encode(DrinkSpec(blackDoor)), encoding: .utf8)!
        let json = """
        {"id":"0b0c2e4b-3c3e-4520-9113-9b803aa9375a","drink_id":"black-door","drink_name":"The Black Door","version":2,
         "author_name":"Maya","note":"Less bitter","changes":[{"kind":"changed","label":"Fresh Espresso","old":"1.5 oz","new":"1 oz"}],
         "spec":\(spec),"created_at":"2026-12-09T05:12:50.58+00:00","mine":false,"seen_by_me":false,"seen_count":1}
        """
        let c = try JSONDecoder().decode(TeamChange.self, from: Data(json.utf8))
        XCTAssertEqual(c.summary, "Fresh Espresso 1.5 oz → 1 oz")
        XCTAssertNotEqual(c.date, .distantPast)
        XCTAssertEqual(c.spec, DrinkSpec(blackDoor))
    }

    func testTeamCodes() {
        XCTAssertEqual(TeamCode.normalise("bdh7q2"), "BDH-7Q2")
        XCTAssertEqual(TeamCode.normalise(" BDH - 7Q2 "), "BDH-7Q2")
        XCTAssertNil(TeamCode.normalise("BDH-7Q"))
        XCTAssertEqual(TeamCode.from(url: URL(string: "mixology://join/BDH-7Q2")!), "BDH-7Q2")
        XCTAssertNil(TeamCode.from(url: URL(string: "https://example.com/join/BDH-7Q2")!))
        XCTAssertEqual(TeamCode.from(url: TeamCode.link("8T4-3AW")), "8T4-3AW")
    }

    func testCaptionTiming() {
        let starts = [0, 0.31, 0.44, 0.7]
        XCTAssertEqual(CaptionTiming.spoken(at: -1, starts: starts), 0)
        XCTAssertEqual(CaptionTiming.spoken(at: 0, starts: starts), 1)
        XCTAssertEqual(CaptionTiming.spoken(at: 0.5, starts: starts), 3)
        XCTAssertEqual(CaptionTiming.spoken(at: 9, starts: starts), 4)
        let est = CaptionTiming.estimatedStarts(["Shake", "it", "hard."], duration: 1.2)
        XCTAssertEqual(est.count, 3)
        XCTAssertEqual(est[0], 0)
        XCTAssertTrue(est[1] > 0 && est[2] > est[1] && est[2] < 1.2)
        XCTAssertEqual(CaptionTiming.wordIndex(atCharacter: 0, in: "Shake it hard"), 0)
        XCTAssertEqual(CaptionTiming.wordIndex(atCharacter: 6, in: "Shake it hard"), 1)
        XCTAssertEqual(CaptionTiming.wordIndex(atCharacter: 9, in: "Shake it hard"), 2)
    }

    func testHopeContextCarriesTheTeamSpec() {
        var s = DrinkSpec(blackDoor); s.glass = "Coupe"
        let drinks = HouseBook.drinks.map { $0.id == "black-door" ? $0.applying(s) : $0 }
        let ctx = HopeContext.context(.recite("black-door"), drinks: drinks)
        XCTAssertTrue(ctx.contains("Glass: Coupe"))
        XCTAssertTrue(ctx.contains("1.5 oz Licor 43"))
        XCTAssertTrue(ctx.contains("recite The Black Door"))
        XCTAssertTrue(HopeContext.opening(.recite("black-door"), drinks: drinks).contains("The Black Door"))
        XCTAssertLessThan(HopeContext.context(.quiz, drinks: drinks).count, 12000, "fits the server's context limit")
    }
}
