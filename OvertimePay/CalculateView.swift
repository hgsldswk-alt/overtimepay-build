import SwiftUI

struct CalculateView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editingDay: Int?
    @State private var preview: OvertimeRule?
    @State private var nextWeek: Date?
    @State private var typedRate: String?
    @FocusState private var rateFocused: Bool

    var body: some View {
        let week = model.week
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Overtime Pay").font(.title.weight(.heavy))
                chips
                rateField
                Card {
                    weekPicker(week)
                    WeekChart(days: week.days, calendar: model.calendar) { editingDay = $0 }
                }
                if model.state.shifts.isEmpty {
                    StateCard(tone: .white, tag: String(localized: "Get started"), title: String(localized: "Pick your rule and hourly rate"),
                              detail: String(localized: "Then tap a day to add your hours."), image: "firstOpen")
                        .accessibilityIdentifier("first-open")
                    PrimaryButton(String(localized: "Add hours")) { editingDay = 1 }
                        .accessibilityIdentifier("add-hours")
                } else if !invalidRate {
                    NavigationLink {
                        BreakdownView()
                    } label: {
                        VStack(spacing: 4) { result(week) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("show-breakdown")
                    .accessibilityHint("Opens the breakdown and payslip check")
                }
                monthlyLimit(week)
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 20)
        }
        .foregroundStyle(Palette.ink)
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { rateFocused = false }
            }
        }
        .navigationDestination(item: $editingDay) { index in
            WeekInputView(week: model.week, selected: index, calendar: model.calendar)
        }
        .navigationDestination(item: $preview) { rule in
            RulePreviewView(rule: rule)
        }
        .alert("Save this week before switching?", isPresented: Binding(
            get: { nextWeek != nil }, set: { if !$0 { nextWeek = nil } }
        ), presenting: nextWeek) { date in
            if !model.state.shifts.isEmpty {
                Button("Save and switch") {
                    if model.savePeriod() { model.openWeek(date) }
                }
            }
            Button("Discard changes", role: .destructive) { model.openWeek(date) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Switching weeks replaces the current draft.")
        }
    }

    private var chips: some View {
        let current = model.state.rule
        let primary: [OvertimeRule] = [.usFederal, .california, .japan]
        let featured = primary.contains(current) ? primary : [current] + primary
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(featured) { rule in
                    Button {
                        if model.canUse(rule) { model.select(rule) }
                        else { preview = rule }
                    } label: {
                        chip(rule.displayName, selected: rule.id == current.id)
                    }
                    .accessibilityIdentifier("chip-\(rule.id)")
                    .accessibilityAddTraits(rule.id == current.id ? .isSelected : [])
                }
                Button { model.tab = .rules } label: { chip(String(localized: "Custom"), selected: false) }
                    .accessibilityIdentifier("chip-custom")
                ForEach(OvertimeRule.builtIn.filter { !featured.contains($0) }) { rule in
                    Button {
                        if model.canUse(rule) { model.select(rule) }
                        else { preview = rule }
                    } label: { chip(rule.displayName, selected: false) }
                    .accessibilityIdentifier("chip-\(rule.id)")
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func chip(_ text: String, selected: Bool) -> some View {
        HStack(spacing: 4) {
            if selected { Image(systemName: "checkmark").font(.caption.bold()) }
            Text(text).font(.footnote.bold())
        }
        .foregroundStyle(selected ? Color.white : Palette.ink)
        .padding(.horizontal, 11).padding(.vertical, 7)
        .background(selected ? Palette.blue : Color.white, in: Capsule())
        .overlay { Capsule().strokeBorder(selected ? Palette.blue : Palette.line, lineWidth: 1.5) }
        .frame(minHeight: 40).contentShape(Rectangle())
    }

    private func rate(_ text: String) -> Double? {
        let raw = text.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        let pieces = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count <= 2, pieces.count < 2 || pieces[1].count <= 2,
              raw.allSatisfy({ $0.isNumber || $0 == "." }),
              let number = Double(raw), number > 0, number <= 99999999.99 else { return nil }
        return number
    }

    private var invalidRate: Bool { typedRate.map { rate($0) == nil } ?? false }

    private var rateField: some View {
        let text = Binding<String>(get: {
            typedRate ?? model.state.rate.formatted(.number.grouping(.never).precision(.fractionLength(2)))
        }, set: { input in
            typedRate = input
            if let newRate = rate(input) { model.state.rate = newRate }
        })
        let currency = model.state.currency
        return Card {
            VStack(alignment: .leading, spacing: 2) {
                Text("Hourly rate").font(.caption.bold()).foregroundStyle(Palette.muted)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(currency)
                    TextField(0.0.formatted(.number.precision(.fractionLength(2))), text: text).keyboardType(.decimalPad).focused($rateFocused)
                        .accessibilityLabel("Hourly rate").accessibilityIdentifier("hourly-rate")
                        .onChange(of: rateFocused) { _, focused in
                            if !focused && !invalidRate { typedRate = nil }
                        }
                    Text("/hr").font(.subheadline.bold()).foregroundStyle(Palette.muted)
                    if rateFocused || invalidRate {
                        Button {
                            typedRate = rateFocused ? "" : nil
                        } label: {
                            Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(Palette.muted)
                        }.accessibilityLabel(rateFocused ? "Clear rate" : "Revert rate")
                    }
                }
                .font(.system(.title, design: .rounded, weight: .heavy))
                if invalidRate {
                    Text("Enter a rate above zero with up to two decimal places.")
                        .font(.footnote).foregroundStyle(.red)
                }
            }
        }
    }

    private func weekPicker(_ week: WeekSummary) -> some View {
        let current = WorkWeek.start(Date(), model.calendar) == week.start
        let start = week.start.formatted(.dateTime.month(.abbreviated).day().year())
        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(current ? String(localized: "This week · tap a day to edit") : String(localized: "Week of \(start)"))
                    .font(.caption.bold()).foregroundStyle(Palette.muted)
                if !current {
                    Button("Back to this week") { switchWeek(Date()) }
                        .foregroundStyle(Palette.blue).font(.caption.bold())
                }
            }
            Spacer(minLength: 0)
            ForEach([-1, 1], id: \.self) { step in
                Button {
                    if let newDate = model.calendar.date(byAdding: .day, value: 7 * step, to: model.date) {
                        switchWeek(newDate)
                    }
                } label: {
                    Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                        .font(.subheadline.bold()).foregroundStyle(Palette.blue)
                        .frame(width: 38, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel(step < 0 ? "Previous week" : "Next week")
                .accessibilityIdentifier(step < 0 ? "previous-week" : "next-week")
            }
        }
        .disabled(invalidRate)
    }

    private func switchWeek(_ date: Date) {
        rateFocused = false
        if model.unsaved { nextWeek = date }
        else { model.openWeek(date) }
    }

    @ViewBuilder private func result(_ week: WeekSummary) -> some View {
        let b = week.total
        let pay = b.overtimePay(rate: week.rate, rule: week.rule)
        if b.overtimeHours + b.holidayHours + b.nightHours > 0 {
            StateCard(tone: .blue, tag: String(localized: "Overtime & premiums"), title: money(pay, week.currency),
                      detail: tierText(b), image: "hero", tiers: b)
        } else {
            StateCard(tone: .green, tag: String(localized: "This period"), title: String(localized: "No overtime this period"),
                      detail: String(localized: "\(decimal(b.regular)) h regular · \(money(b.pay(rate: week.rate, rule: week.rule), week.currency))"),
                      image: "noOvertime")
        }
        HStack {
            Text("Breakdown & payslip check").font(.subheadline.bold())
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold())
        }
        .foregroundStyle(Palette.blue).padding(.horizontal, 6).frame(minHeight: 44)
    }

    private func tierText(_ b: Breakdown) -> String {
        var labels = b.byMultiplier.keys.sorted().map { factor in
            String(localized: "\(decimal(b.byMultiplier[factor] ?? 0)) h \(decimal(factor))×")
        }
        if b.holidayHours > 0 { labels.append(String(localized: "\(decimal(b.holidayHours)) h holiday")) }
        if b.nightHours > 0 { labels.append(String(localized: "\(decimal(b.nightHours)) h night")) }
        return labels.joined(separator: " · ")
    }

    @ViewBuilder private func monthlyLimit(_ week: WeekSummary) -> some View {
        if let limit = week.rule.monthlyLimit, model.isPro {
            let month = model.date.formatted(.dateTime.month(.wide))
            let detail = String(localized: "\(month) · \(decimal(week.monthHours)) of \(decimal(limit)) h overtime")
            switch OvertimeEngine.limit(week.monthHours, rule: week.rule) {
            case .ok:
                Card {
                    Text(detail).font(.subheadline.bold())
                    ProgressView(value: week.monthHours, total: limit)
                }
            case .near(let left):
                StateCard(tone: .yellow, tag: String(localized: "Near the monthly limit"),
                          title: String(localized: "\(decimal(left)) h left in \(month)"), detail: detail, image: "nearLimit")
            case .over(let excess):
                StateCard(tone: .coral, tag: String(localized: "Monthly limit exceeded"),
                          title: String(localized: "Over by \(decimal(excess)) h"), detail: detail, image: "overLimit")
            }
        }
    }
}

private struct WeekChart: View {
    let days: [DaySummary]
    let calendar: Calendar
    let edit: (Int) -> Void

    var body: some View {
        let maximum = max(8.0, days.map { $0.shift?.paidHours ?? 0 }.max() ?? 0)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(days.indices, id: \.self) { index in
                let day = days[index]
                let name = day.date.formatted(.dateTime.weekday(.abbreviated))
                Button { edit(index) } label: {
                    VStack(spacing: 3) {
                        column(day, maximum: maximum)
                        Text(name).font(.caption.bold())
                        Text(hours(day.shift)).font(.caption).foregroundStyle(Palette.muted)
                    }
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("day-\(index)")
                .accessibilityLabel("\(name), \(hours(day.shift)), \(decimal(day.shift?.paidHours ?? 0)) paid hours")
            }
        }
    }

    private func column(_ day: DaySummary, maximum: Double) -> some View {
        let b = day.breakdown
        let height: CGFloat = 110
        let unit = height / CGFloat(maximum)
        let premium = b.overtimeHours + b.holidayHours
        return VStack(spacing: 0) {
            Palette.yellow.frame(height: unit * CGFloat(premium))
            Palette.blue.frame(height: unit * CGFloat(b.regular))
        }
        .frame(maxWidth: 36)
        .overlay(alignment: .top) {
            if b.nightHours > 0 {
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.yellow))
                    var stripes = Path()
                    for x in stride(from: -size.height, to: size.width, by: 8) {
                        stripes.move(to: CGPoint(x: x, y: 0))
                        stripes.addLine(to: CGPoint(x: x + size.height, y: size.height))
                    }
                    context.stroke(stripes, with: .color(Palette.gold), lineWidth: 4)
                }
                .frame(height: CGFloat(b.nightHours) * unit)
            }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6))
        .frame(height: height, alignment: .bottom)
    }

    private func hours(_ shift: Shift?) -> String {
        guard let shift else { return String(localized: "Day off") }
        let start = calendar.component(.hour, from: shift.start)
        let end = calendar.component(.hour, from: shift.end)
        if calendar.component(.minute, from: shift.start) != 0 || calendar.component(.minute, from: shift.end) != 0 {
            return String(localized: "\(decimal(shift.paidHours))h")
        }
        let overnight = !calendar.isDate(shift.start, inSameDayAs: shift.end)
        if overnight && end == 0 { return String(localized: "\(start)–24") }
        return overnight ? String(localized: "\(start)–\(end)+") : String(localized: "\(start)–\(end)")
    }
}
