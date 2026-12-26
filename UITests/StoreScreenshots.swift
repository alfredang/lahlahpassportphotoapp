import XCTest

/// Captures the App Store screenshots with drawn portraits, never a real person's photo.
/// Run on a freshly installed app on a 6.9-inch simulator with the status bar set to 9:41.
final class StoreScreenshots: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(demo: Bool, country: String) {
        app.launchArguments = ["-defaultCountry", country, "-appearance", "light"]
        app.launchEnvironment = demo ? ["PASSPORT_DEMO": "1"] : [:]
        app.launch()
    }

    func testStoreScreenshots() {
        launch(demo: false, country: "SG")
        XCTAssertTrue(app.buttons["Take a Selfie"].waitForExistence(timeout: 40))
        shot("1home")

        let edit = app.buttons["Crop, Filters & Background"]
        for country in ["EU", "CA", "AU", "GB", "US", "SG"] {
            launch(demo: true, country: country)
            XCTAssertTrue(edit.waitForExistence(timeout: 120))
        }
        app.tab("Photo").tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Singapore photo'")).firstMatch.waitForExistence(timeout: 40))
        shot("2photos")

        app.tab("Create").tap()
        edit.tap()
        XCTAssertTrue(app.sliders["Zoom"].waitForExistence(timeout: 40))
        shot("3crop")
        app.buttons["Filters"].tap()
        app.buttons["Bright"].tap()
        shot("4filters")
        app.buttons["Cancel"].tap()

        app.tab("Settings").tap()
        shot("5settings")
    }
}
