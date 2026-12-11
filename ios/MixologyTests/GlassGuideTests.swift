import XCTest
@testable import Mixology

final class GlassGuideTests: XCTestCase {
    private func pour(_ i: String, _ oz: Double) -> RecipeStep {
        RecipeStep(kind: .pour, ingredient: i, ml: Oz.ml(oz))
    }

    private func drink(_ glass: String, ice: String?, _ steps: [RecipeStep]) -> Recipe {
        Recipe(id: "t", name: "Test", style: "", glass: glass, garnish: "", steps: steps, ice: ice)
    }

    func testGlassNamesMatchTheCatalogue() {
        XCTAssertEqual(GlassGuide.glass(named: "Collins glass")?.name, "Collins")
        XCTAssertEqual(GlassGuide.glass(named: "Chilled coupe")?.name, "Coupe")
        XCTAssertEqual(GlassGuide.glass(named: "Double rocks")?.name, "Double rocks")
        XCTAssertEqual(GlassGuide.glass(named: "Rocks, salted rim")?.name, "Rocks")
        XCTAssertNil(GlassGuide.glass(named: "Teacup"))
    }

    func testIceReading() {
        XCTAssertEqual(GlassGuide.ice("king cube", glass: nil), .kingCube)
        XCTAssertEqual(GlassGuide.ice("crushed", glass: nil), .crushed)
        XCTAssertEqual(GlassGuide.ice("none", glass: nil), .none)
        XCTAssertEqual(GlassGuide.ice(nil, glass: GlassGuide.glass(named: "Coupe")), .none)
        XCTAssertEqual(GlassGuide.ice(nil, glass: GlassGuide.glass(named: "Collins")), .cubes)
    }

    func testBubblesDoNotDilute() {
        let shaken = drink("Collins", ice: "cubes", [pour("tequila", 2), pour("lime", 1), pour("soda water", 2),
                                                    RecipeStep(kind: .shake, seconds: 12)])
        // 3 oz still x 1.25 shaken + 2 oz soda
        XCTAssertEqual(GlassGuide.liquid(shaken).base, 5.75, accuracy: 0.001)
    }

    func testKeepsAGlassThatFillsWell() {
        let sour = drink("Rocks", ice: "king cube", [pour("bourbon", 2), pour("lemon", 0.75), pour("honey syrup", 0.75),
                                                     RecipeStep(kind: .shake, seconds: 12)])
        let p = GlassGuide.recommend(sour)
        XCTAssertEqual(p.glass.name, "Rocks")
        XCTAssertTrue(GlassGuide.acceptable.contains(p.fill), "\(p.fill)")
    }

    func testMovesAnUnderfilledUpDrinkToASmallerGlass() {
        // 3.5 oz shaken is about 4.4 oz: a sad 63% coupe, a proper Nick & Nora.
        let small = drink("Coupe", ice: "none", [pour("tequila", 1.5), pour("lime", 1), pour("honey", 0.5), pour("pomegranate", 0.5),
                                                 RecipeStep(kind: .shake, seconds: 12)])
        let p = GlassGuide.recommend(small)
        XCTAssertEqual(p.glass.name, "Nick & Nora")
        XCTAssertEqual(p.ice, .none)
        XCTAssertEqual(p.percent, 80)
    }

    func testMovesAnOverflowingDrinkToABiggerGlassOfTheSameService() {
        let big = drink("Rocks", ice: "cubes", [pour("tequila", 2), pour("mandarin juice", 1.5), pour("lime", 1),
                                                pour("honey", 0.5), pour("soda water", 2), RecipeStep(kind: .shake, seconds: 12)])
        let p = GlassGuide.recommend(big)
        XCTAssertFalse(p.glass.up)
        XCTAssertGreaterThan(p.glass.oz, 10)
        XCTAssertLessThanOrEqual(p.fill, 0.95)
    }

    func testToppedDrinksFillToTarget() {
        let spritz = drink("Wine glass", ice: "cubes", [pour("Aperol", 2), act("Top with 3 oz prosecco")])
        let p = GlassGuide.recommend(spritz)
        XCTAssertTrue(GlassGuide.acceptable.contains(p.fill), "\(p.fill)")
        XCTAssertGreaterThan(p.liquidOz, 2.2) // the top-up counts
        XCTAssertTrue(p.label.contains("Wine glass"))
        XCTAssertTrue(p.fillPhrase.contains("wine glass"))
    }

    func testApplySetsGlassAndIce() {
        let r = GlassGuide.apply(drink("Coupe", ice: nil, [pour("gin", 1.5), pour("lemon", 0.75), pour("syrup", 0.5),
                                                          RecipeStep(kind: .shake, seconds: 10)]))
        XCTAssertEqual(r.glass, "Nick & Nora")
        XCTAssertEqual(r.ice, "none")
    }

    func testStyleEscapeIsCleaned() {
        XCTAssertEqual(RecipeBook.cleanStyle("Shaken b7 citrus fizz"), "Shaken · citrus fizz")
        XCTAssertEqual(RecipeBook.cleanStyle("Built \\u00b7 spritz"), "Built · spritz")
        XCTAssertEqual(RecipeBook.cleanStyle("Stirred · bitter"), "Stirred · bitter")
    }

    func testOldBarScanSavesAreStillLabelled() {
        var r = drink("Rocks", ice: nil, [])
        XCTAssertFalse(r.isBarScan)
        r.look = "Amber over a king cube"
        XCTAssertTrue(r.isBarScan)
        r.look = nil
        r.origin = Recipe.barScanOrigin
        XCTAssertTrue(r.isBarScan)
    }

    private func act(_ t: String) -> RecipeStep { RecipeStep(kind: .action, text: t) }
}
