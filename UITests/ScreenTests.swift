import XCTest

final class ScreenTests: XCTestCase {
    func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func testNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
        app.launch()
        for tab in ["Reminders","Birthdays","Calendar","More","Reminders"] {
            let button = app.buttons[tab].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout:10))
            button.tap()
            capture(tab)
        }
        app.buttons["add"].firstMatch.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout:5))
        capture("Quick")
        app.buttons["details"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout:5))
        capture("Editor")
        let rule = app.buttons["repeatRule"].firstMatch
        if rule.exists {
            rule.tap()
            capture("Repeat")
        }
    }
}
