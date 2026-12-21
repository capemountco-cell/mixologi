import UIKit
import XCTest
@testable import Mixology

final class BarScanTests: XCTestCase {
    func testMergeDedupesAcrossBatchesAndKeepsFirstSpelling() {
        var shelf = BarScan.merge([], [ScannedIngredient(name: "Bourbon", category: "spirit"),
                                       ScannedIngredient(name: "Fresh lime", category: "fruit")])
        shelf = BarScan.merge(shelf, [ScannedIngredient(name: "bourbon", category: "spirit"),
                                      ScannedIngredient(name: "limes", category: "fruit"),
                                      ScannedIngredient(name: "Campari", category: "liqueur")])
        XCTAssertEqual(shelf.map(\.name), ["Bourbon", "Fresh lime", "Campari"])
    }

    func testMergeSkipsRemovedAndBlankNames() {
        let shelf = BarScan.merge([], [ScannedIngredient(name: "  ", category: "other"),
                                       ScannedIngredient(name: "Aperol", category: "liqueur"),
                                       ScannedIngredient(name: "Prosecco", category: "wine")],
                                  removed: [BarScan.key("aperol")])
        XCTAssertEqual(shelf.map(\.name), ["Prosecco"])
    }

    func testBatchesSendUploadsAloneAndSnapsInSixes() {
        let snap = false, upload = true
        XCTAssertEqual(BarScan.nextBatch([], force: true), 0)
        XCTAssertEqual(BarScan.nextBatch([upload, upload, snap], force: false), 1)
        XCTAssertEqual(BarScan.nextBatch([snap, snap], force: false), 0)
        XCTAssertEqual(BarScan.nextBatch([snap, snap], force: true), 2)
        XCTAssertEqual(BarScan.nextBatch([snap, snap, upload], force: false), 2)
        XCTAssertEqual(BarScan.nextBatch(Array(repeating: snap, count: 9), force: false), BarScan.batchSize)
    }

    func testLongInventoryIsSampledAcrossCategories() {
        let short = [ScannedIngredient(name: "Gin", category: "spirit"), ScannedIngredient(name: "Lime", category: "fruit")]
        XCTAssertEqual(BarScan.pantry(short), short)
        let long = (0..<150).map { ScannedIngredient(name: "Whiskey \($0)", category: "spirit") }
            + [ScannedIngredient(name: "Lime", category: "fruit"), ScannedIngredient(name: "Tonic", category: "mixer")]
        let picked = BarScan.pantry(long)
        XCTAssertEqual(picked.count, BarScan.pantryLimit)
        XCTAssertEqual(Set(picked.map(\.id)).count, picked.count)
        XCTAssertTrue(picked.contains { $0.name == "Lime" } && picked.contains { $0.name == "Tonic" })
    }

    func testUploadsAreShrunkUnderTheServerLimit() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 4000), format: format).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 3000, height: 4000))
        }
        let jpeg = try XCTUnwrap(BurstCamera.detailed(XCTUnwrap(big.pngData())))
        XCTAssertLessThanOrEqual(jpeg.count, 1_100_000)
        XCTAssertEqual(UIImage(data: jpeg)?.size.height, 2048)
        XCTAssertNil(BurstCamera.detailed(Data("not a photo".utf8)))
    }

    func testGlassFamilies() {
        XCTAssertEqual(BarScan.family("Chilled coupe"), .coupe)
        XCTAssertEqual(BarScan.family("Collins Glass"), .highball)
        XCTAssertEqual(BarScan.family("Chilled flute"), .flute)
        XCTAssertEqual(BarScan.family("Martini"), .martini)
        XCTAssertEqual(BarScan.family("Wine Glass"), .wine)
        XCTAssertEqual(BarScan.family("Rocks, salted rim"), .rocks)
        XCTAssertEqual(BarScan.family("Specialty Glass"), .rocks)
    }

    func testReferencesMatchTheGlassAndAreHousePhotos() {
        let photos = Set(HouseBook.drinks.compactMap(\.photo))
        for glass in ["Coupe", "Collins", "Flute", "Martini", "Wine glass", "Rocks"] {
            let refs = BarScan.references(forGlass: glass)
            XCTAssertEqual(refs.count, BarScan.referenceCount, glass)
            XCTAssertEqual(Set(refs).count, refs.count, glass)
            XCTAssertTrue(refs.allSatisfy(photos.contains), glass)
        }
        let flute = HouseBook.drinks.first { BarScan.family($0.glass) == .flute }?.photo
        XCTAssertEqual(BarScan.references(forGlass: "Champagne flute").first, flute)
    }

    func testAIRecipeKeepsBlurbAndLook() {
        let r = RecipeBook.fromAI([
            "name": "Back Bar Bramble", "style": "Shaken · sour", "glass": "Rocks", "garnish": "Blackberry",
            "blurb": "Jammy, tart and bright.", "look": "Deep purple over crushed ice.",
            "steps": [["kind": "pour", "ingredient": "gin", "oz": 2.0, "seconds": 0, "text": ""],
                      ["kind": "shake", "ingredient": "", "oz": 0, "seconds": 12, "text": ""]],
        ])
        XCTAssertEqual(r?.blurb, "Jammy, tart and bright.")
        XCTAssertEqual(r?.look, "Deep purple over crushed ice.")
        XCTAssertNil(r?.photo)
    }

    func testOlderSavedRecipesStillDecode() throws {
        let old = #"{"id":"ai-1","name":"Old","style":"Shaken","glass":"Coupe","garnish":"","custom":true,"steps":[]}"#
        let r = try JSONDecoder().decode(Recipe.self, from: Data(old.utf8))
        XCTAssertNil(r.photo)
        XCTAssertNil(r.blurb)
        var withPhoto = r
        withPhoto.photo = "ai-1.jpg"
        let round = try JSONDecoder().decode(Recipe.self, from: JSONEncoder().encode(withPhoto))
        XCTAssertEqual(round.photo, "ai-1.jpg")
    }
}
