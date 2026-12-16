import XCTest
@testable import Mixology

final class CheatSheetTests: XCTestCase {
    func testFractions() {
        XCTAssertEqual(CheatSheet.pretty("1.5 oz"), "1½ oz")
        XCTAssertEqual(CheatSheet.pretty(".75 oz"), "¾ oz")
        XCTAssertEqual(CheatSheet.pretty(".25oz"), "¼ oz")
        XCTAssertEqual(CheatSheet.pretty("0.25 oz"), "¼ oz")
        XCTAssertEqual(CheatSheet.pretty("1 bar spoon (.125 oz)"), "1 bar spoon (⅛ oz)")
        XCTAssertEqual(CheatSheet.pretty("2 dashes"), "2 dashes")
        XCTAssertEqual(CheatSheet.pretty("2.5 oz"), "2½ oz")
    }

    func testEveryPrintedDrinkHasAWrittenCue() {
        for d in HouseBook.drinks {
            XCTAssertTrue(CheatSheet.hasWrittenCue(d), "\(d.id) has no cue for \(CheatSheet.signature(d))")
        }
    }

    func testChangedSpecFallsBackToCountedCue() {
        var d = HouseBook.drink("phat-mints")!
        d.ingredients[0].amount = "2 oz"
        XCTAssertFalse(CheatSheet.hasWrittenCue(d))
        let cue = CheatSheet.cue(for: d)
        XCTAssertTrue(cue.contains("2"), cue)
        XCTAssertTrue(cue.hasSuffix("."), cue)
    }

    func testTeamLemondropKeepsItsCue() {
        var d = HouseBook.drink("blackberry-lemondrop")!
        d.ingredients = [
            HouseIngredient(amount: "2 oz", item: "Skyy Vodka", batched: true),
            HouseIngredient(amount: ".5 oz", item: "Giffard Mure", batched: true),
            HouseIngredient(amount: "1 oz", item: "Lemon"),
            HouseIngredient(amount: "1 oz", item: "Simple Syrup"),
            HouseIngredient(amount: ".25oz", item: "Blackberry puree syrup"),
        ]
        XCTAssertTrue(CheatSheet.hasWrittenCue(d))
    }

    func testPrepSkipsPurchasedAndDuplicates() {
        let prep = CheatSheet.prep(HouseBook.drinks)
        XCTAssertFalse(prep.contains { $0.name == "Black Sugar" })
        XCTAssertEqual(Set(prep.map(\.name)).count, prep.count)
        XCTAssertTrue(prep.contains { $0.name == "Black Tea Syrup" })
    }

    func testFlightTable() {
        let flight = HouseBook.drinks.filter { $0.flight != nil }
        let rows = CheatSheet.flightTable(flight)
        XCTAssertEqual(rows.first?.item, "Licor 43")
        XCTAssertEqual(rows.first?.cells, ["1 oz", "½ oz", "½ oz", "½ oz"])
        XCTAssertEqual(rows.last?.item, "Garnish")
        XCTAssertEqual(CheatSheet.flightColumn("Peanut Butter Carajillo", in: flight), "Peanut Butter")
    }

    @MainActor
    func testMakesAPDF() throws {
        let url = try CheatSheetPDF.make(drinks: HouseBook.drinks)
        let data = try Data(contentsOf: url)
        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)))
        let doc = CGPDFDocument(url as CFURL)
        XCTAssertNotNil(doc)
        XCTAssertGreaterThanOrEqual(doc?.numberOfPages ?? 0, 2)
    }
}
