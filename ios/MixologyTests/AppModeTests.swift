import XCTest
@testable import Mixology

final class AppModeTests: XCTestCase {
    func testTeamTabOnlyInLeadMode() {
        XCTAssertEqual(AppTab.tabs(for: .mixologist), [.tonight, .book, .practice, .me])
        XCTAssertEqual(AppTab.tabs(for: .lead), [.tonight, .team, .book, .practice, .me])
    }

    func testUnknownModeFallsBackToMixologist() {
        XCTAssertNil(AppMode(rawValue: "bartender"))
        XCTAssertEqual(AppMode.mixologist.title, "Mixologist")
    }

    func testAmountDropsTheIngredientName() {
        XCTAssertEqual(TonightView.amount("1.5 oz Vanilla Syrup", label: "Vanilla Syrup"), "1.5 oz")
        XCTAssertEqual(TonightView.amount("Rocks", label: "Glass"), "Rocks")
    }

    func testRemindNames() {
        XCTAssertEqual(TonightView.names(["Sofie Lund", "Jordan"]), "Sofie & Jordan")
        XCTAssertEqual(TonightView.names(["Ana"]), "Ana")
        XCTAssertEqual(TonightView.names(["A", "B", "C"]), "3 people")
    }
}
