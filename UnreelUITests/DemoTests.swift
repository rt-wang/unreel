import XCTest

/// Walkthroughs that double as demos: run one while recording the
/// simulator (`xcrun simctl io booted recordVideo`) to get a screen capture.
/// The pauses are there so a recording is watchable.
final class DemoTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        // Start from the defaults: Instagram and YouTube shown, filters at
        // their defaults. (Values passed as launch arguments would override
        // anything the test changes, so reset instead.)
        app.launchArguments = ["-resetDefaults", "-switchHintShown", "<integer>3</integer>"]
    }

    private var eye: XCUIElement { app.descendants(matching: .any)["eyeButton"].firstMatch }

    private func pause(_ seconds: Double = 1) { Thread.sleep(forTimeInterval: seconds) }

    /// Taps the switch itself (the right end of a toggle row).
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    /// Settings → + adds TikTok and X → they pop onto the home screen →
    /// X's filters → swipe X away again.
    func testAddAppsInSettings() {
        app.launch()
        pause(2)
        app.buttons["Settings"].tap()
        pause(1.5)
        app.buttons["Add app"].tap()
        pause(1)
        app.buttons["TikTok"].tap()
        pause(1)
        app.buttons["Add app"].tap()
        pause(1)
        app.buttons["X"].tap()
        pause(1.2)
        app.buttons["Done"].tap()
        pause(2.5)
        XCTAssertTrue(app.buttons["TikTok"].exists)
        if !app.buttons["X"].exists { print("HIERARCHY\n" + app.debugDescription) }
        XCTAssertTrue(app.buttons["X"].exists)
        app.buttons["Settings"].tap()
        pause(1.2)
        app.cells.containing(.staticText, identifier: "X").firstMatch.tap()
        pause(2)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        pause(1)
        app.cells.containing(.staticText, identifier: "X").firstMatch.swipeLeft()
        pause(1)
        app.buttons["Remove"].tap()
        pause(1.2)
        app.buttons["Done"].tap()
        pause(2.5)
        XCTAssertFalse(app.buttons["X"].exists)
    }

    /// TikTok with "No For You feed" on, then off, then on again.
    func testTikTokForYouFilter() {
        app.launch()
        app.buttons["Settings"].tap()
        app.buttons["Add app"].tap()
        app.buttons["TikTok"].tap()
        app.buttons["Done"].tap()
        pause(1.5)
        app.buttons["TikTok"].tap()
        pause(9)            // loads; the For You feed stays empty
        eye.tap()
        pause(1.5)
        app.buttons["TikTok"].press(forDuration: 1.0)
        pause(0.8)
        app.buttons["Filters"].tap()
        pause(1.5)
        let forYou = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'No For You feed'")).firstMatch
        flip(forYou)
        pause(1.2)
        app.buttons["Done"].tap()
        pause(1)
        app.buttons["TikTok"].tap()
        pause(9)            // the feed is back
        eye.tap()
        pause(1.5)
    }

    /// YouTube and Instagram fill the status bar and home indicator areas
    /// with their own colours.
    func testEdgeToEdge() {
        app.launch()
        pause(1.5)
        app.buttons["YouTube"].tap()
        pause(8)
        app.swipeUp()
        pause(2)
        eye.press(forDuration: 1.0)
        pause(1)
        app.buttons["Switch to Instagram"].tap()
        pause(8)
        eye.tap()
        pause(1.5)
    }
}
