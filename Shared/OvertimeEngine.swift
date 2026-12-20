import Foundation


struct Shift: Codable, Hashable {
    var start: Date
    var end: Date
    var breakMinutes: Int = 0
    var holiday = false

    var paidHours: Double { max(0, end.timeIntervalSince(start) / 3600 - Double(breakMinutes) / 60) }
}

struct Tier: Codable, Hashable {
    var after: Double
    var multiplier: Double
}

struct OvertimeRule: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var daily: [Tier] = []
    var weeklyAfter: Double? = 40
    var weeklyMultiplier = 1.5
    var seventhDay = false
    var nightStartHour = 22
    var nightEndHour = 5
    var nightPremium = 0.0
    var holidayMultiplier: Double? = nil
    var monthlyOTAfter: Double? = nil
    var monthlyOTMultiplier = 1.5
    var monthlyLimit: Double? = nil

    static let usFederal = OvertimeRule(id: "us", name: "US Federal")
    static let california = OvertimeRule(id: "ca", name: "California",
                                         daily: [Tier(after: 8, multiplier: 1.5), Tier(after: 12, multiplier: 2)],
                                         seventhDay: true)
    static let japan = OvertimeRule(id: "jp", name: "Japan",
                                    daily: [Tier(after: 8, multiplier: 1.25)], weeklyMultiplier: 1.25,
                                    nightPremium: 0.25, holidayMultiplier: 1.35,
                                    monthlyOTAfter: 60, monthlyOTMultiplier: 1.5, monthlyLimit: 45)
    static let ontario = OvertimeRule(id: "on", name: "Canada · Ontario", weeklyAfter: 44)
    static let australia = OvertimeRule(id: "au", name: "Australia (award, simple)",
                                        daily: [Tier(after: 7.6, multiplier: 1.5), Tier(after: 9.6, multiplier: 2)],
                                        weeklyAfter: 38, holidayMultiplier: 2.5)
    static let taiwan = OvertimeRule(id: "tw", name: "Taiwan",
                                     daily: [Tier(after: 8, multiplier: 1.34), Tier(after: 10, multiplier: 1.67)],
                                     weeklyAfter: nil, holidayMultiplier: 2, monthlyLimit: 46)
    static let uk = OvertimeRule(id: "uk", name: "UK (contract rate)", weeklyAfter: 40)
    static let builtIn = [usFederal, california, japan, ontario, australia, taiwan, uk]
}

struct Breakdown: Equatable {
    var regular = 0.0
    var byMultiplier: [Double: Double] = [:]
    var nightHours = 0.0
    var holidayHours = 0.0

    var overtimeHours: Double { byMultiplier.values.reduce(0, +) }

    func pay(rate: Double, rule: OvertimeRule) -> Double {
        var p = regular * rate
        for (m, h) in byMultiplier { p += h * rate * m }
        p += holidayHours * rate * (rule.holidayMultiplier ?? 1)
        p += nightHours * rate * rule.nightPremium
        return (p * 100).rounded() / 100
    }
    func overtimePay(rate: Double, rule: OvertimeRule) -> Double {
        let all = pay(rate: rate, rule: rule)
        return ((all - regular * rate) * 100).rounded() / 100
    }
}

enum OvertimeEngine {
    static func week(_ shifts: [Shift], rule: OvertimeRule, calendar: Calendar = .current) -> Breakdown {
        var b = Breakdown()
        var straight = 0.0
        let sorted = shifts.sorted { $0.start < $1.start }
        let workDays = Set(sorted.filter { $0.paidHours > 0 }.map { calendar.startOfDay(for: $0.start) })
        for (i, s) in sorted.enumerated() {
            let h = s.paidHours
            guard h > 0 else { continue }
            b.nightHours += night(s, rule: rule, calendar: calendar)
            if s.holiday, rule.holidayMultiplier != nil { b.holidayHours += h; continue }
            var tiers = rule.daily
            if rule.seventhDay, workDays.count == 7, i == sorted.count - 1 {
                tiers = [Tier(after: 0, multiplier: 1.5), Tier(after: 8, multiplier: 2)]
            }
            var base = h
            if let first = tiers.first {
                base = min(h, first.after)
                for (k, t) in tiers.enumerated() {
                    let upper = k + 1 < tiers.count ? tiers[k + 1].after : .infinity
                    let part = max(0, min(h, upper) - t.after)
                    if part > 0 { b.byMultiplier[t.multiplier, default: 0] += part }
                }
            }
            if let w = rule.weeklyAfter {
                let room = max(0, w - straight)
                let over = max(0, base - room)
                if over > 0 { b.byMultiplier[rule.weeklyMultiplier, default: 0] += over }
                b.regular += base - over
            } else {
                b.regular += base
            }
            straight += base
        }
        return b
    }

    static func month(_ weeks: [Breakdown], rule: OvertimeRule) -> Breakdown {
        var total = Breakdown()
        for w in weeks {
            total.regular += w.regular; total.nightHours += w.nightHours; total.holidayHours += w.holidayHours
            for (m, h) in w.byMultiplier { total.byMultiplier[m, default: 0] += h }
        }
        if let cap = rule.monthlyOTAfter {
            let ot = total.overtimeHours
            if ot > cap {
                var excess = ot - cap
                for m in total.byMultiplier.keys.sorted() where excess > 0 {
                    let take = min(excess, total.byMultiplier[m]!)
                    total.byMultiplier[m]! -= take
                    total.byMultiplier[rule.monthlyOTMultiplier, default: 0] += take
                    excess -= take
                }
            }
        }
        return total
    }

    static func night(_ s: Shift, rule: OvertimeRule, calendar: Calendar) -> Double {
        guard rule.nightPremium > 0 else { return 0 }
        var hours = 0.0
        var day = calendar.startOfDay(for: s.start).addingTimeInterval(-86_400)
        while day < s.end {
            let ns = calendar.date(bySettingHour: rule.nightStartHour, minute: 0, second: 0, of: day)!
            let ne = calendar.date(bySettingHour: rule.nightEndHour, minute: 0, second: 0, of: day.addingTimeInterval(86_400))!
            let a = max(ns, s.start), b = min(ne, s.end)
            if b > a { hours += b.timeIntervalSince(a) / 3600 }
            day = day.addingTimeInterval(86_400)
        }
        return hours
    }

    enum LimitState: Equatable { case ok, near(left: Double), over(by: Double) }
    static func limit(_ overtime: Double, rule: OvertimeRule) -> LimitState {
        guard let l = rule.monthlyLimit else { return .ok }
        if overtime > l { return .over(by: overtime - l) }
        if overtime >= l * 0.8 { return .near(left: l - overtime) }
        return .ok
    }
}
