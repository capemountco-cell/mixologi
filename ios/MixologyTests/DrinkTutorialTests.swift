import XCTest
@testable import Mixology

final class DrinkTutorialTests: XCTestCase {
    func testClipIDs() {
        XCTAssertEqual(DrinkTutorial.clipID(drinkID: "black-door", step: 0), "drink:black-door:0")
        XCTAssertEqual(DrinkTutorial.clipID(drinkID: "black-door", step: 12), "drink:black-door:12")
        XCTAssertNil(DrinkTutorial.clipID(drinkID: "Black Door", step: 0))
        XCTAssertNil(DrinkTutorial.clipID(drinkID: "", step: 0))
        XCTAssertNil(DrinkTutorial.clipID(drinkID: "black-door", step: 100))
        XCTAssertNil(DrinkTutorial.clipID(drinkID: "black-door", step: -1))
        XCTAssertTrue(DrinkTutorial.isDrinkClip("drink:black-door:3"))
        XCTAssertFalse(DrinkTutorial.isDrinkClip("two-1"))
    }

    /// Every house drink step must be a valid server clip id, or its tutorial could never get clips.
    func testEveryHouseDrinkStepHasAClipID() {
        for d in HouseBook.drinks {
            for n in d.steps.indices {
                XCTAssertNotNil(DrinkTutorial.clipID(drinkID: d.id, step: n), "\(d.id) step \(n)")
            }
        }
    }

    func testRenderFields() throws {
        let d = try XCTUnwrap(HouseBook.drink("black-door"))
        let f = DrinkTutorial.renderFields(for: d, step: 1)
        XCTAssertEqual(f["step"] as? String, "Dry shake")
        XCTAssertEqual(f["drink_name"] as? String, "The Black Door")
        XCTAssertEqual(f["glass"] as? String, "Rocks")
        XCTAssertEqual(f["ice"] as? String, "King Cube")
        XCTAssertEqual((f["ingredients"] as? [String])?.first, "1.5 oz Licor 43")
        XCTAssertTrue(DrinkTutorial.renderFields(for: d, step: 99).isEmpty)
    }

    func testSpokenSteps() throws {
        let d = try XCTUnwrap(HouseBook.drink("black-door"))
        XCTAssertEqual(DrinkTutorial.spoken(d, step: 0), "The Black Door. Step one. Licor 43, Eclipse rum and espresso into the tin.")
        XCTAssertEqual(DrinkTutorial.spoken(d, step: 1), "Step 2. Dry shake.")
        XCTAssertEqual(DrinkTutorial.spoken(d, step: 40), "")
    }

    func testReadyCount() throws {
        let d = try XCTUnwrap(HouseBook.drink("black-door"))
        let ready: Set<String> = ["drink:black-door:0", "drink:black-door:2", "drink:other:1"]
        XCTAssertEqual(DrinkTutorial.readyCount(d) { ready.contains($0) }, 2)
    }
}
