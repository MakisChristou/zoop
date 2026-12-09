import XCTest

@MainActor final class WrappedTests: XCTestCase {
  func testBrowseYearAndShareOneCard() {
    let app = XCUIApplication()
    app.launchArguments = [
      "-demoSerial", "WRAPPED-TEST", "-demoScreen", "trends",
      "-serverURL", "http://127.0.0.1:28476", "-ingestToken", "ui-test-token", "-onboarded", "YES",
    ]
    app.launch()
    let entry = app.buttons["openWrapped"]
    XCTAssertTrue(entry.waitForExistence(timeout: 20))
    entry.tap()
    let year = Calendar(identifier: .gregorian).component(.year, from: Date())
    XCTAssertTrue(app.staticTexts["No recorded days in \(year)."].waitForExistence(timeout: 12))
    XCTAssertFalse(app.buttons["Next year"].isEnabled)
    app.buttons["Previous year"].tap()
    let share = app.buttons["shareWrappedCard"]
    XCTAssertTrue(share.waitForExistence(timeout: 10))
    capture(app, "Wrapped cover")
    app.buttons["Next card"].tap()
    XCTAssertTrue(app.staticTexts["Your biggest step day"].waitForExistence(timeout: 5))
    capture(app, "Wrapped steps")
    app.swipeLeft()
    XCTAssertTrue(app.staticTexts["per recorded night"].waitForExistence(timeout: 5))
    capture(app, "Wrapped sleep")
    app.buttons["Next card"].tap()
    XCTAssertTrue(app.staticTexts["Your year in training"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Next card"].isEnabled)
    capture(app, "Wrapped training")
    share.tap()
    let sheet = app.descendants(matching: .any)["ActivityListView"].firstMatch
    XCTAssertTrue(sheet.waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["Save to Files"].exists)
    app.buttons["header.closeButton"].tap()
    app.buttons["Close Wrapped"].tap()
    XCTAssertTrue(entry.waitForExistence(timeout: 5))
  }

  private func capture(_ app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
