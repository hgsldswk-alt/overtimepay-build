import XCTest

final class WeekSummaryTests: XCTestCase {
    private let cal = WorkWeek.calendar

    private func day(_ number: Int) -> Date {
        let first = cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        return cal.date(byAdding: .day, value: number - 1, to: first)!
    }

    private func shift(_ number: Int, hours: Int, startHour: Int = 8) -> Shift {
        let start = cal.date(byAdding: .hour, value: startHour, to: day(number))!
        return Shift(start: start, end: cal.date(byAdding: .hour, value: hours, to: start)!)
    }

    private func saved(_ shifts: [Shift], rule: OvertimeRule) -> SavedPeriod {
        let result = OvertimeEngine.week(shifts, rule: rule, calendar: cal)
        return SavedPeriod(ruleID: rule.id, rate: 20, shifts: shifts, paid: nil,
                           expected: result.pay(rate: 20, rule: rule), overtimeHours: result.overtimeHours,
                           currency: "EUR", ruleSnapshot: rule)
    }

    func testFederalThresholdDoesNotRestartAtMonthBoundary() {
        var state = AppState()
        state.shifts = (27...30).map { shift($0, hours: 9) } + [shift(32, hours: 9)]
        let week = WeekSummary(state: state, date: day(32))
        XCTAssertEqual(week.start, day(27))
        XCTAssertEqual(week.days.count, 7)
        XCTAssertNil(week.days[4].shift)
        XCTAssertEqual(week.days[5].breakdown.regular, 4)
        XCTAssertEqual(week.days[5].breakdown.byMultiplier, [1.5: 5])
        XCTAssertEqual(week.monthHours, 5)
        XCTAssertEqual(WeekSummary(state: state, date: day(31)).monthHours, 0)
        XCTAssertEqual(week.total, OvertimeEngine.week(state.shifts, rule: .usFederal, calendar: cal))
    }

    func testSeventhDayPremiumIsAllocatedOnlyToSaturday() {
        var state = AppState()
        state.ruleID = OvertimeRule.california.id
        state.shifts = (6...11).map { shift($0, hours: 4) } + [shift(12, hours: 11)]
        let week = WeekSummary(state: state, date: day(12))
        XCTAssertEqual(week.total.regular, 24)
        XCTAssertTrue(week.days.prefix(6).allSatisfy { $0.breakdown.overtimeHours == 0 })
        XCTAssertEqual(week.days[6].breakdown.byMultiplier, [1.5: 8, 2: 3])
        XCTAssertEqual(week.total, OvertimeEngine.week(state.shifts, rule: .california, calendar: cal))
    }

    func testOvernightBelongsToStartMonthAndMonthlyTierResets() {
        var state = AppState()
        state.ruleID = OvertimeRule.japan.id
        state.history = [20, 13, 6].map { first in
            let days = (first...first + 4).map { shift($0, hours: $0 == 24 ? 11 : 12) }
            return saved(days, rule: .japan)
        }
        state.shifts = [shift(31, hours: 10, startHour: 18), shift(32, hours: 11)]
        let december = WeekSummary(state: state, date: day(31))
        let january = WeekSummary(state: state, date: day(32))
        XCTAssertEqual(december.monthHours, 61)
        XCTAssertEqual(january.monthHours, 3)
        XCTAssertEqual(december.days[4].breakdown.byMultiplier, [1.25: 1, 1.5: 1])
        XCTAssertEqual(december.days[4].breakdown.nightHours, 6)
        XCTAssertEqual(january.days[5].breakdown.byMultiplier, [1.25: 3])
        XCTAssertEqual(january.total, december.total)
        XCTAssertEqual(january.total.byMultiplier, [1.25: 4, 1.5: 1])
    }

    func testDraftOverridesSavedWeekAndEachPriorWeekCountsOnce() {
        var state = AppState()
        state.ruleID = OvertimeRule.california.id
        state.selectedDate = day(14)
        state.shifts = [shift(14, hours: 11)]
        state.history = [
            saved([shift(14, hours: 12)], rule: .california),
            saved([shift(7, hours: 10)], rule: .california),
            saved([shift(7, hours: 16)], rule: .california),
            saved([shift(1, hours: 12)], rule: .japan)
        ]
        let draft = WeekSummary(state: state, date: day(14))
        XCTAssertEqual(draft.total.overtimeHours, 3)
        XCTAssertEqual(draft.monthHours, 5)
        let next = WeekSummary(state: state, date: day(21))
        XCTAssertEqual(next.total, Breakdown())
        XCTAssertEqual(next.monthHours, 5)
    }

    func testWidgetUsesRequestedWeeksSavedSnapshotInsteadOfOldDraft() {
        var state = AppState()
        state.shifts = [shift(7, hours: 8)]
        var snapshot = OvertimeRule.california
        snapshot.daily = [Tier(after: 6, multiplier: 2)]
        state.history = [saved([shift(14, hours: 9)], rule: snapshot)]
        let current = WeekSummary(state: state, date: day(15))
        XCTAssertEqual(current.start, day(13))
        XCTAssertEqual(current.rule, snapshot)
        XCTAssertEqual(current.rate, 20)
        XCTAssertEqual(current.currency, "EUR")
        XCTAssertEqual(current.total.overtimePay(rate: current.rate, rule: current.rule), 120)
        XCTAssertEqual(current.monthHours, 3)
    }

    func testInjectedWeekBoundarySeparatesDraftFromSavedWeek() {
        var mondayFirst = cal
        mondayFirst.firstWeekday = 2
        var state = AppState()
        state.shifts = [shift(13, hours: 8)]
        state.history = [saved([shift(14, hours: 10)], rule: .california)]
        let week = WeekSummary(state: state, date: day(14), calendar: mondayFirst)
        XCTAssertEqual(week.start, day(14))
        XCTAssertEqual(week.total.overtimeHours, 2)
    }

    func testPayslipComparesRoundedCents() {
        XCTAssertEqual(Compare.check(expected: 1493.75, paid: 1441.25), .short(52.5))
        XCTAssertEqual(Compare.check(expected: 100, paid: 100.004), .matches)
        XCTAssertEqual(Compare.check(expected: 100, paid: 100.006), .over(0.01))
    }

    func testRuleCodeRoundTripPreservesTermsWithFreshCustomID() throws {
        var rule = OvertimeRule.japan
        rule.name = "夜勤 / Night + 25%"
        let code = RuleCode.encode(rule)
        XCTAssertTrue(code.hasPrefix("OT1:"))
        XCTAssertFalse(code.contains { "+/=".contains($0) })
        var decoded = try XCTUnwrap(RuleCode.decode("  \(code)\n"))
        XCTAssertTrue(decoded.id.hasPrefix("custom-"))
        XCTAssertNotEqual(decoded.id, rule.id)
        decoded.id = rule.id
        XCTAssertEqual(decoded, rule)
        XCTAssertNil(RuleCode.decode("OT1:!"))
        XCTAssertNil(RuleCode.decode("OT2:" + String(code.dropFirst(4))))
    }

    func testLegacyStoreDecodesWithoutDraftAndSnapshotFields() throws {
        let data = Data("""
        {"ruleID":"us","rate":25,"currency":"USD","shifts":[],"customRules":[],"purchasedPro":true,
         "history":[{"id":"DF17C930-86C1-4FC9-A8D0-5EF5E07C0CC2","savedAt":0,"ruleID":"us",
                     "rate":20,"shifts":[],"paid":950,"expected":950,"overtimeHours":5}]}
        """.utf8)
        let state = try JSONDecoder().decode(AppState.self, from: data)
        XCTAssertNil(state.selectedDate)
        XCTAssertNil(state.draftPaid)
        XCTAssertTrue(state.purchasedPro)
        let record = try XCTUnwrap(state.history.first)
        XCTAssertEqual(record.paid, 950)
        XCTAssertNil(record.ruleSnapshot)
        XCTAssertNil(record.currency)
    }
}
