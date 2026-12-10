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
    XCTAssertLessThan(entry.frame.width, app.frame.width / 2)
    capture(app, "Trends compact entry")
    entry.tap()
    let year = Calendar(identifier: .gregorian).component(.year, from: Date())
    XCTAssertTrue(app.staticTexts["No recorded days in \(year)."].waitForExistence(timeout: 12))
    XCTAssertFalse(app.buttons["Next year"].isEnabled)
    app.buttons["Previous year"].tap()
    let share = app.buttons["shareWrappedCard"]
    XCTAssertTrue(share.waitForExistence(timeout: 10))
    capture(app, "Wrapped cover")
    app.buttons["Next card"].tap()
    XCTAssertTrue(app.staticTexts["Which day took you furthest?"].waitForExistence(timeout: 5))
    capture(app, "Wrapped quiz")
    app.buttons["Show record"].tap()
    XCTAssertTrue(app.staticTexts["Your biggest step day"].waitForExistence(timeout: 5))
    capture(app, "Wrapped steps")
    app.swipeLeft()
    XCTAssertTrue(app.staticTexts["per recorded night"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["23:10"].exists)
    XCTAssertTrue(app.staticTexts["00:27"].exists)
    capture(app, "Wrapped sleep")
    app.buttons["Go to Streak"].tap()
    XCTAssertTrue(app.staticTexts["Your green streak"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["4 days"].exists)
    capture(app, "Wrapped streak")
    app.buttons["Go to Load"].tap()
    XCTAssertTrue(app.staticTexts["Your biggest day"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Next morning’s recovery · 79%"].exists)
    capture(app, "Wrapped load")
    app.buttons["Go to Training"].tap()
    XCTAssertTrue(app.staticTexts["You made time to train."].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Replay Wrapped"].isEnabled)
    XCTAssertTrue(app.staticTexts["Most workouts · May"].exists)
    capture(app, "Wrapped training")
    share.tap()
    let sheet = app.descendants(matching: .any)["ActivityListView"].firstMatch
    XCTAssertTrue(sheet.waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["Save to Files"].exists)
    app.buttons["header.closeButton"].tap()
    app.buttons["Replay Wrapped"].tap()
    app.buttons["Go to Steps"].tap()
    XCTAssertTrue(app.buttons["Show record"].waitForExistence(timeout: 5))
    let guess = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH %@", "wrappedGuess-")
    ).firstMatch
    guess.tap()
    XCTAssertTrue(app.staticTexts["Here’s the record."].waitForExistence(timeout: 5))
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
