import XCTest

/// Walks to the cheat sheet the way a bartender would, at a watchable pace. CI records the simulator
/// while this runs to make the how-to video; it is also a check that the sheet opens and can print.
final class CheatSheetDemoTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCheatSheetFromHouseBook() {
        let app = XCUIApplication()
        app.launchArguments = ["-app.onboarded.bar", "YES", "-uitest.seed.mode", "mixologist", "-app.mode.chosen", "YES"]
        app.launch()

        let intro = app.descendants(matching: .any)["launch-intro"]
        wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: intro)], timeout: 20)
        pause(1.5)

        let book = app.buttons["House Book"]
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()
        pause(2)

        let card = app.buttons["Cheat sheet"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        pause(1.5)
        card.tap()

        let preview = app.descendants(matching: .any)["cheat-sheet-preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 15))
        pause(3)
        preview.swipeUp(velocity: .slow)
        pause(2)
        preview.swipeUp(velocity: .slow)
        pause(2)
        preview.swipeDown(velocity: .fast)
        preview.swipeDown(velocity: .fast)
        pause(1.5)

        let print = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "print")).firstMatch
        XCTAssertTrue(print.waitForExistence(timeout: 5))
        print.tap()
        pause(4)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }
}
