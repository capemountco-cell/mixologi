import XCTest

/// Launches the real app and checks it gets past the intro to a usable screen.
final class LaunchTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(mode: String, teamState: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-app.onboarded.bar", "YES", "-uitest.seed.mode", mode, "-app.mode.chosen", "YES"]
        if let teamState {
            // Saved team state, as plist data, so the launch runs the team check like a teammate's phone.
            let hex = Data(teamState.utf8).map { String(format: "%02x", $0) }.joined()
            app.launchArguments += ["-team.state.v1", "<\(hex)>"]
        }
        app.launch()
        return app
    }

    private func waitForIntroToLeave(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let intro = app.descendants(matching: .any)["launch-intro"]
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: intro)
        wait(for: [gone], timeout: 20)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testMixologistLaunchReachesTonight() {
        let app = launch(mode: "mixologist")
        waitForIntroToLeave(app)
        XCTAssertTrue(app.buttons["Me"].waitForExistence(timeout: 5))
        app.buttons["Me"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "mode")).firstMatch.waitForExistence(timeout: 5))
    }

    func testLeadOnATeamLaunchReachesTonight() {
        let state = """
        {"team":{"id":"00000000-0000-4000-8000-000000000000","code":"BDH-7Q2","name":"The Black Door"},
         "me":{"name":"T. St. John","role":"lead"},
         "members":[{"key":"a","name":"T. St. John","role":"lead","is_me":true,"seen_latest":true},
                    {"key":"b","name":"Marcus","role":"member","is_me":false,"seen_latest":false,"memorised":4,"deck_total":18}],
         "changes":[]}
        """
        let app = launch(mode: "lead", teamState: state)
        waitForIntroToLeave(app)
        XCTAssertTrue(app.buttons["Team"].waitForExistence(timeout: 5))
        app.buttons["Team"].tap()
        app.buttons["Me"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "mode")).firstMatch.waitForExistence(timeout: 5))
    }

    func testPushedScreensKeepTheTabBar() {
        let app = launch(mode: "mixologist")
        waitForIntroToLeave(app)
        XCTAssertTrue(app.buttons["Practice"].waitForExistence(timeout: 5))
        app.buttons["Practice"].tap()
        let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Saved recipes")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.tap()
        XCTAssertTrue(app.staticTexts["RECIPES"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Me"].isHittable, "The tab bar should stay on the Recipes screen")
        app.buttons["Me"].tap()
        let history = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "history")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.tap()
        let title = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Progress")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Tonight"].isHittable, "The tab bar should stay on History")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testBarScanOffersUploadsAboveTheFold() {
        let app = launch(mode: "mixologist")
        waitForIntroToLeave(app)
        XCTAssertTrue(app.buttons["Practice"].waitForExistence(timeout: 5))
        app.buttons["Practice"].tap()
        let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Invent drinks from")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        // Bar Scan asks for the camera; answer so the alert doesn't cover the screen or the next test.
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if alert.waitForExistence(timeout: 5) { alert.buttons.element(boundBy: alert.buttons.count - 1).tap() }
        let upload = app.buttons["Upload photos"]
        XCTAssertTrue(upload.waitForExistence(timeout: 5))
        XCTAssertTrue(upload.isHittable, "Upload should show without scrolling")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSwitchingModeOnMeKeepsTheScreen() {
        let app = launch(mode: "lead")
        waitForIntroToLeave(app)
        XCTAssertTrue(app.buttons["Me"].waitForExistence(timeout: 5))
        app.buttons["Me"].tap()
        let mode = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "mode")).firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label ==[c] %@", "mixologist")).firstMatch.tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 5), "Me should still show after switching to Mixologist")
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["Team"])
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed, "The Team tab should leave in Mixologist mode")
        app.buttons.matching(NSPredicate(format: "label ==[c] %@", "lead")).firstMatch.tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 5), "Me should still show after switching back to Lead")
        XCTAssertTrue(app.buttons["Team"].waitForExistence(timeout: 5))
    }
}
