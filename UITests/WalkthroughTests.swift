import XCTest

/// Walks through every tab with a drawn portrait and keeps a screenshot of each screen.
final class WalkthroughTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(demo: Bool, _ settings: [String] = []) {
        app.launchArguments = settings
        app.launchEnvironment = demo ? ["PASSPORT_DEMO": "1"] : [:]
        app.launch()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func reveal(_ element: XCUIElement) {
        for _ in 0..<12 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.isHittable, "\(element)")
    }

    func testTabsInOrder() {
        launch(demo: false)
        let tabs = ["Create", "Photo", "Feedback", "Settings"].map { app.tab($0).frame.minX }
        XCTAssertEqual(tabs, tabs.sorted())
        shot("home")
        app.tab("Feedback").tap()
        shot("feedback")
    }

    func testCreateEditReopenAndDelete() {
        launch(demo: true)
        let edit = app.buttons["Crop, Filters & Background"]
        XCTAssertTrue(edit.waitForExistence(timeout: 120))
        shot("result")

        edit.tap()
        XCTAssertTrue(app.sliders["Zoom"].waitForExistence(timeout: 40))
        app.sliders["Zoom"].adjust(toNormalizedSliderPosition: 0.4)
        app.images["Photo preview"].swipeUp(velocity: .slow)
        XCTAssertTrue(app.buttons["Reset crop"].isEnabled)
        shot("crop")
        app.buttons["Filters"].tap()
        app.buttons["Warm"].tap()
        shot("filters")
        app.buttons["Background"].tap()
        shot("background")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Warm filter applied"].waitForExistence(timeout: 40))

        app.tab("Photo").tap()
        let photos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Singapore photo'"))
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 30))
        shot("photos")

        // After a restart the photo is still there, with its edits.
        launch(demo: false)
        app.tab("Photo").tap()
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 30))
        let count = photos.count
        photos.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Warm filter applied"].waitForExistence(timeout: 60))
        shot("detail")
        let delete = app.buttons["Delete Photo"]
        reveal(delete)
        delete.tap()
        XCTAssertTrue(app.staticTexts["Delete this photo?"].waitForExistence(timeout: 30))
        app.buttons.matching(identifier: "Delete Photo").allElementsBoundByIndex.first { $0.isHittable }!.tap()
        XCTAssertTrue(app.navigationBars["Your Photos"].waitForExistence(timeout: 30))
        XCTAssertEqual(photos.count, count - 1)
    }

    /// iPad only: every main screen fits when the iPad is turned on its side.
    func testLandscapeOnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        launch(demo: false)
        XCTAssertTrue(app.buttons["Take a Selfie"].waitForExistence(timeout: 40))
        XCTAssertGreaterThan(app.windows.firstMatch.frame.width, app.windows.firstMatch.frame.height)
        shot("land-home")
        launch(demo: true)
        let edit = app.buttons["Crop, Filters & Background"]
        XCTAssertTrue(edit.waitForExistence(timeout: 120))
        XCTAssertTrue(edit.isHittable)
        shot("land-result")
        edit.tap()
        XCTAssertTrue(app.sliders["Zoom"].waitForExistence(timeout: 40))
        XCTAssertGreaterThan(app.images["Photo preview"].frame.height, 200)
        shot("land-crop")
        app.buttons["Cancel"].tap()
        app.tab("Photo").tap()
        shot("land-photos")
        app.tab("Settings").tap()
        shot("land-settings")
    }

    func testSettings() {
        launch(demo: true)
        XCTAssertTrue(app.buttons["Crop, Filters & Background"].waitForExistence(timeout: 120))
        app.tab("Settings").tap()
        XCTAssertTrue(app.buttons["Light"].isSelected, "light is the default")
        shot("settings")
        app.buttons["Dark"].tap()
        shot("settings-dark")
        app.tab("Create").tap()
        shot("result-dark")
        app.tab("Settings").tap()
        app.buttons["System"].tap()
        app.buttons["Light"].tap()

        let delete = app.buttons["Delete All Photos"]
        reveal(delete)
        delete.tap()
        app.buttons.matching(NSPredicate(format: "label MATCHES 'Delete [0-9]+ photos?'")).firstMatch.tap()
        app.tab("Photo").tap()
        XCTAssertTrue(app.staticTexts["No photos yet"].waitForExistence(timeout: 30))
        shot("photos-empty")
        app.buttons["Create a Photo"].tap()
        XCTAssertTrue(app.buttons["Take a Selfie"].waitForExistence(timeout: 30), "the deleted photo is gone from Create too")
    }
}

extension XCUIApplication {
    /// A tab, in the bottom bar on iPhone and the top bar on iPad.
    func tab(_ name: String) -> XCUIElement {
        let bottom = tabBars.buttons[name]
        return bottom.exists ? bottom : buttons[name].firstMatch
    }
}
