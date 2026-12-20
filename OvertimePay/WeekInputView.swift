import SwiftUI

private struct ShiftRow: Identifiable {
    enum Status { case blank, off, working }
    let date: Date
    var id: Date { date }
    var status: Status
    var start: Date
    var end: Date
    var rest: String
    var nextDay: Bool
    var holiday: Bool

    init(date: Date, source: Shift?, blank: Bool, calendar: Calendar) {
        self.date = date
        status = source != nil ? .working : (blank ? .blank : .off)
        start = source?.start ?? calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date
        end = source?.end ?? calendar.date(bySettingHour: 17, minute: 0, second: 0, of: date) ?? date
        rest = String(source?.breakMinutes ?? 0)
        nextDay = source.map { !calendar.isDate($0.start, inSameDayAs: $0.end) } ?? false
        holiday = source?.holiday ?? false
    }

    func times(_ cal: Calendar) -> (Date, Date)? {
        func clock(_ source: Date, on target: Date) -> Date? {
            let hour = cal.component(.hour, from: source)
            let minute = cal.component(.minute, from: source)
            guard let result = cal.date(bySettingHour: hour, minute: minute, second: 0, of: target),
                  cal.isDate(result, inSameDayAs: target),
                  cal.component(.hour, from: result) == hour,
                  cal.component(.minute, from: result) == minute else { return nil }
            return result
        }
        guard let lastDay = cal.date(byAdding: .day, value: nextDay ? 1 : 0, to: date),
              let from = clock(start, on: date), let to = clock(end, on: lastDay) else { return nil }
        return (from, to)
    }

    func needsOvernight(_ cal: Calendar) -> Bool {
        guard status == .working, !nextDay, let (from, to) = times(cal) else { return false }
        return to < from
    }

    func shift(_ cal: Calendar) -> Shift? {
        guard status == .working, let (from, to) = times(cal),
              let minutes = Int(rest.isEmpty ? "0" : rest), minutes >= 0,
              to.timeIntervalSince(from) > Double(minutes) * 60,
              let tomorrow = cal.date(byAdding: .day, value: 1, to: from), to <= tomorrow else { return nil }
        return Shift(start: from, end: to, breakMinutes: minutes, holiday: holiday)
    }
}

struct WeekInputView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [ShiftRow]
    @State private var expanded: Int?
    @State private var missingWeek = false
    @FocusState private var breakFocused: Bool
    private let calendar: Calendar
    private var start: Date { rows[0].date }

    init(week: WeekSummary, selected: Int, calendar: Calendar) {
        self.calendar = calendar
        let empty = week.days.allSatisfy { $0.shift == nil }
        var draft = week.days.map {
            ShiftRow(date: $0.date, source: $0.shift, blank: empty, calendar: calendar)
        }
        if draft.indices.contains(selected) { draft[selected].status = .working }
        _rows = State(initialValue: draft)
        _expanded = State(initialValue: selected)
    }

    private var shifts: [Shift] { rows.compactMap { $0.shift(calendar) } }

    private var overlap: Int? {
        let working = rows.indices.filter { rows[$0].status == .working }
        for offset in [-7, 7] {
            guard let adjacent = calendar.date(byAdding: .day, value: offset, to: start),
                  let saved = model.state.savedWeek(containing: adjacent, calendar: calendar),
                  let index = offset < 0 ? working.first : working.last,
                  let shift = rows[index].shift(calendar) else { continue }
            if saved.shifts.contains(where: { $0.end > shift.start && $0.start < shift.end }) {
                return index
            }
        }
        for (a, b) in zip(working, working.dropFirst()) {
            if let first = rows[a].shift(calendar), let second = rows[b].shift(calendar),
               first.end > second.start { return b }
        }
        return nil
    }

    private var valid: Bool {
        rows.allSatisfy { $0.status != .working || $0.shift(calendar) != nil } && overlap == nil
    }

    private var targetDate: Date {
        WorkWeek.start(model.date, calendar) == start ? model.date : start
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Card {
                    HStack {
                        Text(start.formatted(.dateTime.month(.abbreviated).day().year()))
                        Spacer()
                        Text("Start  –  End")
                    }
                    .font(.caption.bold()).foregroundStyle(Palette.muted)
                    ForEach(rows.indices, id: \.self) { index in
                        dayRow(index)
                    }
                }
                HStack(spacing: 10) {
                    PrimaryButton(String(localized: "Copy last week"), color: Palette.yellow, action: copyLastWeek)
                        .accessibilityIdentifier("copy-last-week")
                    PrimaryButton(String(localized: "Done")) {
                        model.updateShifts(shifts, for: targetDate)
                        dismiss()
                    }
                    .disabled(!valid)
                    .accessibilityIdentifier("week-done")
                }
                if valid { partialSummary }
            }
            .padding(16)
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle(WorkWeek.start(Date(), calendar) == start ? String(localized: "This week") : String(localized: "Edit week"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Close keyboard") { breakFocused = false }
            }
        }
        .alert("No saved hours for last week", isPresented: $missingWeek) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Save the previous week from Breakdown to reuse its shifts here.")
        }
    }

    @ViewBuilder private func dayRow(_ index: Int) -> some View {
        let row = rows[index]
        let name = row.date.formatted(.dateTime.weekday(.abbreviated))
        HStack(spacing: 4) {
            Button {
                expanded = expanded == index ? nil : index
            } label: {
                Text(name).foregroundStyle(expanded == index ? Palette.blue : Palette.ink)
                    .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: 36, height: 44, alignment: .leading)
            }
            .disabled(row.status != .working)
            if row.status == .working {
                clockField(String(localized: "Start"), id: "start", index, $rows[index].start)
                clockField(String(localized: "End"), id: "end", index, $rows[index].end)
                    .overlay(alignment: .topTrailing) {
                        if row.nextDay {
                            Text("+1").font(.caption.bold()).foregroundStyle(Palette.ink)
                                .padding(.horizontal, 4).background(Palette.yellow, in: Capsule())
                                .offset(y: -10).allowsHitTesting(false)
                        }
                    }
                Button {
                    breakFocused = false
                    expanded = expanded == index ? nil : index
                } label: {
                    Image(systemName: "slider.horizontal.3").frame(width: 34, height: 44)
                        .foregroundStyle(Palette.blue)
                }
                .accessibilityLabel("Break and options for \(name)")
                .accessibilityIdentifier("options-\(index)")
            } else {
                Button {
                    rows[index].status = .working
                    expanded = index
                } label: {
                    Text(row.status == .blank ? String(localized: "Add hours") : String(localized: "Day off"))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 9))
                }
                .accessibilityIdentifier("add-day-\(index)")
                if row.status == .blank {
                    Button("Day off") { rows[index].status = .off }
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .font(.subheadline).buttonStyle(.plain)
        if expanded == index && row.status == .working {
            options(index)
        }
        if row.needsOvernight(calendar) {
            Button {
                rows[index].nextDay = true
                expanded = index
            } label: {
                StateCard(tone: .coral, tag: name, title: String(localized: "Crosses midnight?"),
                          detail: String(localized: "End is before start. Tap to finish the next day."), image: "night")
            }
            .buttonStyle(.plain).accessibilityIdentifier("overnight-fix-\(index)")
        } else if row.status == .working && row.shift(calendar) == nil {
            Text("Check the times and break. Use a valid local shift of up to one day with some paid time.")
                .font(.footnote).foregroundStyle(.red)
        } else if overlap == index {
            Text("This shift overlaps another shift. Check this week and the adjacent weeks.")
                .font(.footnote).foregroundStyle(.red)
        }
    }

    private func clockField(_ title: String, id: String, _ index: Int, _ value: Binding<Date>) -> some View {
        DatePicker(title, selection: value, displayedComponents: .hourAndMinute)
            .datePickerStyle(.compact).labelsHidden()
            .frame(maxWidth: .infinity)
            .onChange(of: value.wrappedValue) { expanded = index }
            .accessibilityLabel("\(rows[index].date.formatted(.dateTime.weekday(.wide))) \(title)")
            .accessibilityIdentifier("\(id)-\(index)")
    }

    private func options(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Break")
                TextField("0", text: $rows[index].rest).keyboardType(.numberPad)
                    .focused($breakFocused)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 64)
                    .accessibilityLabel("Break minutes").accessibilityIdentifier("break-\(index)")
                Text("min")
                Spacer()
                Button("Mark off") {
                    breakFocused = false
                    rows[index].status = .off
                    expanded = nil
                }
                .foregroundStyle(Palette.blue).bold().accessibilityIdentifier("off-\(index)")
            }
            Toggle("Ends next day", isOn: $rows[index].nextDay)
                .accessibilityIdentifier("overnight-\(index)")
            Toggle("Holiday", isOn: $rows[index].holiday)
                .accessibilityIdentifier("holiday-\(index)")
            if rows[index].holiday && model.state.rule.holidayMultiplier == nil {
                Text("This rule has no separate holiday rate.").font(.caption).foregroundStyle(Palette.muted)
            }
        }
        .font(.subheadline).padding(10)
        .background(Palette.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }

    private var previewWeek: WeekSummary {
        var draft = model.state
        draft.shifts = shifts
        draft.selectedDate = targetDate
        return WeekSummary(state: draft, date: targetDate)
    }

    @ViewBuilder private var partialSummary: some View {
        let count = rows.filter { $0.status == .blank }.count
        if count > 0 {
            let week = previewWeek
            let gross = week.total.pay(rate: week.rate, rule: week.rule)
            let prompt = count == 1 ? String(localized: "Add hours for one more day")
                                    : String(localized: "Add hours for \(count) more days")
            StateCard(tone: .white, tag: String(localized: "So far · \(money(gross, week.currency)) gross"),
                      title: prompt,
                      detail: String(localized: "Done counts blank days as days off."), image: "hero")
        }
    }

    private func copyLastWeek() {
        guard let previous = calendar.date(byAdding: .day, value: -7, to: start),
              let saved = model.state.savedWeek(containing: previous, calendar: calendar) else {
            missingWeek = true
            return
        }
        rows = rows.map { row in
            let old = saved.shifts.first {
                calendar.component(.weekday, from: $0.start) == calendar.component(.weekday, from: row.date)
            }
            return ShiftRow(date: row.date, source: old, blank: false, calendar: calendar)
        }
        expanded = nil
    }
}
