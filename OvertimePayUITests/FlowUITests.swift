import XCTest

final class FlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        executionTimeAllowance = 900
    }

    private func launch(_ args: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + args
        app.launch()
    }

    @discardableResult
    private func find(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing \(id)", file: file, line: line)
        return element
    }

    private func tap(_ id: String) {
        let element = find(id)
        if !element.isHittable {
            if id == "paywall-close" { app.swipeDown() }
            else { app.swipeUp() }
        }
        XCTAssertTrue(element.isHittable, "Cannot tap \(id)")
        element.tap()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testEmptyFirstOpen() {
        launch()
        find("first-open")
        find("hourly-rate")
        find("add-hours")
        shot("store-en-05-empty")
    }

    func testSampleHome() {
        launch(["-sample"])
        find("show-breakdown")
        for day in 0..<7 { find("day-\(day)") }
        shot("store-en-01-home")
    }

    func testInputAndBreakdown() {
        launch(["-sample", "-pro"])
        tap("day-5")
        find("break-5")
        find("copy-last-week")
        find("week-done")
        shot("store-en-02-input")
        tap("week-done")
        tap("show-breakdown")
        XCTAssertEqual(find("gross-total").label, "$1,493.75")
        find("payslip")
        XCTAssertTrue(find("compare-short").label.contains("$52.50"))
        find("detail-pdf")
        shot("store-en-03-breakdown")
        tap("save-period")
        let done = app.buttons["milestone-done"]
        if done.waitForExistence(timeout: 5) {
            done.tap()
        }
        app.tabBars.buttons["Saved"].tap()
        XCTAssertEqual(find("saved-week").value as? String, "$1,493.75")
    }

    func testAddShiftsAndCompare() {
        launch()
        tap("add-hours")
        tap("add-day-2")
        tap("week-done")
        tap("show-breakdown")
        XCTAssertEqual(find("gross-total").label, "$400.00")
        let field = find("payslip")
        field.tap()
        field.typeText("400")
        find("compare-matches")
        field.typeText("1")
        find("compare-over")
    }

    func testReviewDemo() {
        launch(["-sample", "-pro"])
        sleep(2)
        tap("day-5")
        sleep(2)
        tap("week-done")
        sleep(1)
        tap("show-breakdown")
        find("gross-total")
        sleep(3)
        app.tabBars.buttons["Rules"].tap()
        sleep(3)
        app.tabBars.buttons["Settings"].tap()
        sleep(2)
        app.tabBars.buttons["Calculate"].tap()
        sleep(2)
    }

    func testTabsAndPaywall() {
        launch(["-sample"])
        find("show-breakdown")
        app.tabBars.buttons["Saved"].tap()
        find("saved-empty")
        app.tabBars.buttons["Rules"].tap()
        find("rule-ca")
        find("rule-jp")
        shot("store-en-04-rules")
        app.tabBars.buttons["Settings"].tap()
        tap("settings-pro")
        find("paywall-buy")
        find("paywall-restore")
        shot("paid-01-paywall")
        tap("paywall-buy")
        find("purchase-failed")
        tap("paywall-close")
        app.tabBars.buttons["Calculate"].tap()
        tap("chip-ca")
        tap("rule-apply")
        find("paywall-buy")
        tap("paywall-close")
    }
}
