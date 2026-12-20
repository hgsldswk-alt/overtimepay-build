import Foundation

func decimal(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)))
}

func money(_ amount: Double, _ currency: String) -> String {
    amount.formatted(.currency(code: currency).precision(.fractionLength(2)))
}

enum WorkWeek {
    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 1
        return cal
    }

    static func start(_ date: Date, _ calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}

extension AppState {
    func draftDate(now: Date) -> Date {
        let anchor = selectedDate ?? shifts.first?.start ?? now
        let cal = WorkWeek.calendar
        return WorkWeek.start(anchor, cal) == WorkWeek.start(now, cal) ? now : anchor
    }

    func savedWeek(containing date: Date, calendar: Calendar) -> SavedPeriod? {
        let start = WorkWeek.start(date, calendar)
        return history.first { period in
            guard let shift = period.shifts.first else { return false }
            return WorkWeek.start(shift.start, calendar) == start
        }
    }
}

struct DaySummary: Identifiable {
    let date: Date
    let shift: Shift?
    var breakdown: Breakdown
    var id: Date { date }
}

struct WeekSummary {
    let start: Date
    let rule: OvertimeRule
    let rate: Double
    let currency: String
    let days: [DaySummary]
    let total: Breakdown
    let monthHours: Double

    init(state: AppState, date: Date, calendar cal: Calendar = WorkWeek.calendar) {
        let first = WorkWeek.start(date, cal)
        start = first
        let draft = WorkWeek.start(state.selectedDate ?? state.shifts.first?.start ?? date, cal)
        let saved = draft == first ? nil : state.savedWeek(containing: date, calendar: cal)
        let shifts = draft == first ? state.shifts : (saved?.shifts ?? [])
        let selectedRule = saved?.ruleSnapshot ?? state.allRules.first { $0.id == saved?.ruleID } ?? state.rule
        rule = selectedRule
        currency = saved?.currency ?? state.currency
        rate = saved?.rate ?? state.rate

        var rows = Self.daily(shifts, start: first, rule: selectedRule, calendar: cal)
        var seen = Set([first])
        var earlier: [Date: Double] = [:]
        var monthly = 0.0
        func count(_ row: DaySummary) {
            if cal.isDate(row.date, equalTo: date, toGranularity: .month) {
                monthly += row.breakdown.overtimeHours
            }
            if row.date < first {
                let month = cal.dateInterval(of: .month, for: row.date)?.start ?? row.date
                earlier[month, default: 0] += row.breakdown.overtimeHours
            }
        }

        if draft != first, state.rule.id == selectedRule.id, !state.shifts.isEmpty {
            seen.insert(draft)
            Self.daily(state.shifts, start: draft, rule: state.rule, calendar: cal).forEach(count)
        }
        let last = rows.last?.date ?? first
        for record in state.history where record.ruleID == selectedRule.id {
            guard let day = record.shifts.first?.start else { continue }
            let key = WorkWeek.start(day, cal)
            guard seen.insert(key).inserted else { continue }
            let end = cal.date(byAdding: .day, value: 6, to: key) ?? key
            guard end >= (cal.dateInterval(of: .month, for: first)?.start ?? first),
                  key <= (cal.dateInterval(of: .month, for: last)?.end ?? last) else { continue }
            Self.daily(record.shifts, start: key, rule: record.ruleSnapshot ?? selectedRule,
                       calendar: cal).forEach(count)
        }

        for index in rows.indices {
            let row = rows[index]
            count(row)
            guard let cap = selectedRule.monthlyOTAfter else { continue }
            let month = cal.dateInterval(of: .month, for: row.date)?.start ?? row.date
            var remaining = selectedRule
            remaining.monthlyOTAfter = max(0, cap - earlier[month, default: 0])
            rows[index].breakdown = OvertimeEngine.month([row.breakdown], rule: remaining)
            earlier[month, default: 0] += row.breakdown.overtimeHours
        }
        var aggregate = selectedRule
        aggregate.monthlyOTAfter = nil
        total = OvertimeEngine.month(rows.map(\.breakdown), rule: aggregate)
        days = rows
        monthHours = monthly
    }

    static func daily(_ shifts: [Shift], start: Date, rule: OvertimeRule, calendar: Calendar) -> [DaySummary] {
        var prefix: [Shift] = []
        var previous = Breakdown()
        return (0..<7).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: start) ?? start
            guard let shift = shifts.first(where: { calendar.isDate($0.start, inSameDayAs: date) }) else {
                return DaySummary(date: date, shift: nil, breakdown: Breakdown())
            }
            prefix.append(shift)
            let next = OvertimeEngine.week(prefix, rule: rule, calendar: calendar)
            var part = next
            part.regular -= previous.regular
            part.nightHours -= previous.nightHours
            part.holidayHours -= previous.holidayHours
            for (factor, hours) in previous.byMultiplier {
                let delta = (next.byMultiplier[factor] ?? 0) - hours
                part.byMultiplier[factor] = delta > 0 ? delta : nil
            }
            previous = next
            return DaySummary(date: date, shift: shift, breakdown: part)
        }
    }
}
