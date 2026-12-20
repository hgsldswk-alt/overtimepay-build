import Foundation

struct SavedPeriod: Codable, Hashable, Identifiable {
    var id = UUID()
    var savedAt = Date()
    var ruleID: String
    var rate: Double
    var shifts: [Shift]
    var paid: Double?
    var expected: Double
    var overtimeHours: Double
    var currency: String?
    var ruleSnapshot: OvertimeRule?
}

struct AppState: Codable {
    var ruleID = OvertimeRule.usFederal.id
    var rate = 25.0
    var currency = "USD"
    var shifts: [Shift] = []
    var customRules: [OvertimeRule] = []
    var history: [SavedPeriod] = []
    var purchasedPro = false
    var selectedDate: Date?
    var draftPaid: Double?
    var draftRule: OvertimeRule?
    var lastMilestone: Int?

    var allRules: [OvertimeRule] { OvertimeRule.builtIn + customRules }
    var rule: OvertimeRule {
        if let draftRule, draftRule.id == ruleID { return draftRule }
        return allRules.first { $0.id == ruleID } ?? .usFederal
    }
}

enum Launch {
    static let proID = "com.hgsldswk.overtimepay.pro"
    static let freeRules: Set<String> = ["us", "uk"]   // other templates are Pro (preview allowed)
    static let freeHistory = 3
}

enum StateStore {
    static let group = "group.com.hgsldswk.overtimepay"
    static var url: URL {
        let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("overtime.json")
    }
    static func load() -> AppState {
        guard let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(AppState.self, from: d) else { return AppState() }
        return s
    }
    static func save(_ s: AppState) {
        if let d = try? JSONEncoder().encode(s) { try? d.write(to: url, options: .atomic) }
    }
}

enum RuleCode {
    static func encode(_ r: OvertimeRule) -> String {
        let d = (try? JSONEncoder().encode(r)) ?? Data()
        return "OT1:" + d.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    static func decode(_ s: String) -> OvertimeRule? {
        guard let at = s.range(of: "OT1:") else { return nil }
        let t = String(s[at.lowerBound...].prefix { !$0.isWhitespace && $0 != "&" })
        var b = String(t.dropFirst(4)).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        guard let d = Data(base64Encoded: b), var r = try? JSONDecoder().decode(OvertimeRule.self, from: d),
              (0...24).contains(r.nightStartHour), r.daily.allSatisfy({ $0.after >= 0 && $0.multiplier >= 1 && $0.multiplier <= 5 })
        else { return nil }
        r.id = "custom-" + UUID().uuidString.prefix(8)
        return r
    }
}

enum Compare: Equatable {
    case matches, short(Double), over(Double)
    static func check(expected: Double, paid: Double) -> Compare {
        let d = ((paid - expected) * 100).rounded() / 100
        if abs(d) < 0.01 { return .matches }
        return d < 0 ? .short(-d) : .over(d)
    }
}
