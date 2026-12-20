import XCTest

final class OvertimeEngineTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func shift(_ day: Int, _ from: Int, _ to: Int, holiday: Bool = false) -> Shift {
        let d = cal.date(from: DateComponents(year: 2026, month: 12, day: day))!
        return Shift(start: d.addingTimeInterval(Double(from) * 3600), end: d.addingTimeInterval(Double(to) * 3600), holiday: holiday)
    }

    func testFederalWeeklyOvertime() {
        let week = (14...18).map { shift($0, 8, 17) }
        let b = OvertimeEngine.week(week, rule: .usFederal, calendar: cal)
        XCTAssertEqual(b.regular, 40, accuracy: 0.001)
        XCTAssertEqual(b.byMultiplier[1.5] ?? 0, 5, accuracy: 0.001)
        XCTAssertEqual(b.pay(rate: 20, rule: .usFederal), 950)
    }

    func testCaliforniaDailyTiers() {
        let b = OvertimeEngine.week([shift(14, 7, 20)], rule: .california, calendar: cal)
        XCTAssertEqual(b.regular, 8, accuracy: 0.001)
        XCTAssertEqual(b.byMultiplier[1.5] ?? 0, 4, accuracy: 0.001)
        XCTAssertEqual(b.byMultiplier[2] ?? 0, 1, accuracy: 0.001)
    }

    func testJapanNightAcrossMidnight() {
        let b = OvertimeEngine.week([shift(14, 18, 26)], rule: .japan, calendar: cal)
        XCTAssertEqual(b.nightHours, 4, accuracy: 0.001)
        XCTAssertEqual(b.regular, 8, accuracy: 0.001)
    }

    func testHolidayHours() {
        let b = OvertimeEngine.week([shift(14, 9, 17, holiday: true)], rule: .japan, calendar: cal)
        XCTAssertEqual(b.holidayHours, 8, accuracy: 0.001)
        XCTAssertEqual(b.pay(rate: 1000, rule: .japan), 10800)
    }

    func testMonthlySixtyHourTier() {
        var w = Breakdown(); w.byMultiplier[1.25] = 20
        let m = OvertimeEngine.month([w, w, w, w], rule: .japan)
        XCTAssertEqual(m.byMultiplier[1.25] ?? 0, 60, accuracy: 0.001)
        XCTAssertEqual(m.byMultiplier[1.5] ?? 0, 20, accuracy: 0.001)
    }

    func testLimitStates() {
        XCTAssertEqual(OvertimeEngine.limit(10, rule: .japan), .ok)
        XCTAssertEqual(OvertimeEngine.limit(40, rule: .japan), .near(left: 5))
        XCTAssertEqual(OvertimeEngine.limit(51, rule: .japan), .over(by: 6))
        XCTAssertEqual(OvertimeEngine.limit(99, rule: .usFederal), .ok)
    }

    func testBuiltInsHaveUniqueIDs() {
        XCTAssertEqual(Set(OvertimeRule.builtIn.map(\.id)).count, OvertimeRule.builtIn.count)
    }
}
