import SwiftUI
import UIKit

extension Shift {
    func summary(calendar: Calendar) -> String {
        var time = Date.FormatStyle(date: .omitted, time: .shortened)
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        let from = start.formatted(time)
        let to = end.formatted(time)
        let span = calendar.isDate(start, inSameDayAs: end)
            ? String(localized: "\(from)–\(to)")
            : String(localized: "\(from)–\(to) +1")
        var parts = [span, String(localized: "\(breakMinutes) min break")]
        if holiday { parts.append(String(localized: "Holiday")) }
        return parts.joined(separator: " · ")
    }
}

struct BreakdownReport {
    struct Line: Identifiable {
        enum Kind: Hashable { case regular, overtime(Double), holiday, night }
        let id: Kind
        let title: String
        let hours: String
        let formula: String
        let amount: String
    }

    struct Day: Identifiable {
        let id: Date
        let date: String
        let shift: String
        let lines: [Line]
        let total: String
    }

    let period: String
    let currency: String
    let ruleAndRate: String
    let lines: [Line]
    let gross: String
    let paidAmount: String?
    let comparison: Compare?
    let days: [Day]

    init(week: WeekSummary, paid: Double?, calendar: Calendar) {
        let rule = week.rule
        let rate = week.rate
        let currency = week.currency
        self.currency = currency
        func factorText(_ number: Double) -> String {
            number.formatted(.number.precision(.fractionLength(0...6)))
        }
        let hourly = rate.formatted(.currency(code: currency).precision(.fractionLength(2...6)))
        func tiers(_ result: Breakdown) -> [Line] {
            var rows: [Line] = []
            func add(_ kind: Line.Kind, _ title: String, _ hours: Double, _ factor: Double) {
                guard hours > 0 else { return }
                let formula = String(localized: "\(factorText(hours * 60)) min ÷ 60 × \(hourly) × \(factorText(factor))")
                rows.append(Line(id: kind, title: title, hours: String(localized: "\(decimal(hours)) h"),
                                 formula: formula, amount: money(hours * rate * factor, currency)))
            }
            add(.regular, String(localized: "Regular"), result.regular, 1)
            for (factor, hours) in result.byMultiplier.sorted(by: { $0.key < $1.key }) {
                add(.overtime(factor), String(localized: "\(factorText(factor))× overtime"), hours, factor)
            }
            let holiday = rule.holidayMultiplier ?? 1
            add(.holiday, String(localized: "\(factorText(holiday))× holiday"), result.holidayHours, holiday)
            let premium = rule.nightPremium.formatted(.percent.precision(.fractionLength(0...6)))
            add(.night, String(localized: "Night +\(premium)"), result.nightHours, rule.nightPremium)
            return rows
        }

        func formatter(_ format: String) -> DateFormatter {
            let stamp = DateFormatter()
            stamp.locale = .autoupdatingCurrent
            stamp.calendar = calendar
            stamp.timeZone = calendar.timeZone
            stamp.setLocalizedDateFormatFromTemplate(format)
            return stamp
        }
        let stamp = formatter("yMMMd")
        let end = week.days.last?.date ?? week.start
        period = String(localized: "\(stamp.string(from: week.start)) – \(stamp.string(from: end))")
        ruleAndRate = String(localized: "\(rule.displayName)  ·  \(hourly)/hr (\(currency))")
        lines = tiers(week.total)
        let expected = week.total.pay(rate: rate, rule: rule)
        gross = money(expected, currency)
        paidAmount = paid.map { money($0, currency) }
        comparison = paid.map { Compare.check(expected: expected, paid: $0) }

        let weekday = formatter("MMMEd")
        days = week.days.map { day in
            let date = weekday.string(from: day.date)
            guard let shift = day.shift else {
                return Day(id: day.date, date: date, shift: String(localized: "Day off"), lines: [], total: "")
            }
            let times = shift.summary(calendar: calendar)
            return Day(id: day.date, date: date, shift: times, lines: tiers(day.breakdown),
                       total: money(day.breakdown.pay(rate: rate, rule: rule), currency))
        }
    }

    var resultTitle: String {
        switch comparison {
        case .short(let amount): String(localized: "Short by \(money(amount, currency))")
        case .over(let amount): String(localized: "Paid \(money(amount, currency)) more")
        case .matches: String(localized: "Matches your payslip")
        case nil: ""
        }
    }

    var note: String {
        var text = String(localized: "Gross is rounded after adding all tiers. Rounded rows may add up to a slightly different amount.")
        if lines.contains(where: { $0.id == .night }) {
            text += " " + String(localized: "Night pay is an extra premium on hours already counted.")
        }
        return text
    }

    var text: String {
        var rows = [String(localized: "Overtime Pay"), period, ruleAndRate, ""]
        rows += lines.map { "\($0.title) · \($0.hours) · \($0.amount)" }
        rows.append(String(localized: "Total gross  \(gross)"))
        if let paidAmount {
            rows += [String(localized: "Paid on payslip  \(paidAmount)"), resultTitle]
        }
        for day in days {
            rows += ["", "\(day.date) · \(day.shift)  \(day.total)"]
            rows += day.lines.map { "\($0.title) · \($0.formula) = \($0.amount)" }
        }
        rows += ["", note, String(localized: "Estimate only. Not legal advice.")]
        return rows.joined(separator: "\n")
    }
}

struct DetailPDF: Identifiable {
    let url: URL
    var id: URL { url }

    @MainActor
    init(report: BreakdownReport) throws {
        let file = String(localized: "Overtime Pay") + " \(UUID().uuidString.prefix(8)).pdf"
        url = FileManager.default.temporaryDirectory.appendingPathComponent(file)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        let data = renderer.pdfData { context in
            let blue = UIColor(Palette.blue)
            let ink = UIColor(Palette.ink)
            var y: CGFloat = 0
            var page = 0
            func newPage() {
                context.beginPage()
                page += 1
                let heading = String(localized: "Overtime Pay   /   \(report.period)   /   \(page)")
                (heading as NSString).draw(at: CGPoint(x: 40, y: 32), withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 14), .foregroundColor: blue
                ])
                (String(localized: "Estimate only. Not legal advice.") as NSString).draw(at: CGPoint(x: 40, y: 753),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: ink])
                y = 64
            }
            func row(_ title: String, _ value: String = "", size: CGFloat = 11,
                     bold: Bool = false, keepNext: CGFloat = 0) {
                let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: bold ? .bold : .regular)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: bold ? blue : ink]
                let width: CGFloat = value.isEmpty ? 532 : 370
                func height(_ text: String, width: CGFloat) -> CGFloat {
                    let bounds = (text as NSString).boundingRect(
                        with: CGSize(width: width, height: .greatestFiniteMagnitude),
                        options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
                    return ceil(bounds.height) + 2
                }
                let h = max(height(title, width: width), height(value, width: 154))
                if y + h + keepNext > 734 { newPage() }
                (title as NSString).draw(in: CGRect(x: 40, y: y, width: width, height: h), withAttributes: attributes)
                if !value.isEmpty {
                    var trailing = attributes
                    let style = NSMutableParagraphStyle()
                    style.alignment = .right
                    trailing[.paragraphStyle] = style
                    (value as NSString).draw(in: CGRect(x: 418, y: y, width: 154, height: h), withAttributes: trailing)
                }
                y += h + 4
            }
            newPage()
            row(report.ruleAndRate, size: 13, bold: true)
            for line in report.lines {
                row("\(line.title)  ·  \(line.hours)", line.amount)
            }
            row(String(localized: "Total gross"), report.gross, size: 15, bold: true)
            if let paid = report.paidAmount {
                row(String(localized: "Paid on payslip"), paid, keepNext: 24)
                row(report.resultTitle, size: 13, bold: true)
            }
            for day in report.days {
                y += 8
                row("\(day.date)  ·  \(day.shift)", day.total, bold: true, keepNext: day.lines.isEmpty ? 0 : 24)
                for line in day.lines {
                    row("\(line.title)  ·  \(line.formula)", line.amount)
                }
            }
            y += 10
            row(report.note, size: 10)
        }
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

struct PDFShareSheet: UIViewControllerRepresentable {
    let document: DetailPDF

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [document.url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
