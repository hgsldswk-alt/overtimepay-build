import XCTest

final class RuleCodeTests: XCTestCase {
    func testDecodeFromLinkAndSharedText() {
        let code = RuleCode.encode(.california)
        XCTAssertNotNil(RuleCode.decode(code))
        XCTAssertNotNil(RuleCode.decode("Night rule #OvertimePay\novertimepay://rule?c=\(code)"))
        XCTAssertNotNil(RuleCode.decode("  \(code)&x=1 "))
        let r = RuleCode.decode(code)
        XCTAssertTrue(r?.id.hasPrefix("custom-") ?? false)
        XCTAssertEqual(r?.daily, OvertimeRule.california.daily)
    }

    func testRejectsGarbage() {
        XCTAssertNil(RuleCode.decode("hello"))
        XCTAssertNil(RuleCode.decode("OT1:!!!"))
    }

    func testOldStateWithoutMilestoneDecodes() throws {
        let old = #"{"ruleID":"us","rate":20,"currency":"USD","shifts":[],"customRules":[],"history":[],"purchasedPro":false}"#
        let s = try JSONDecoder().decode(AppState.self, from: Data(old.utf8))
        XCTAssertNil(s.lastMilestone)
    }
}
