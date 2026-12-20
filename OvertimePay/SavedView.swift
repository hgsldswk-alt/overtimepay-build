import SwiftUI

struct SavedView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            if model.state.history.isEmpty {
                StateCard(tone: .white, tag: String(localized: "History"), title: String(localized: "No saved weeks"),
                          detail: String(localized: "Open a breakdown and tap Save week to keep it here."), image: "firstOpen")
                    .accessibilityIdentifier("saved-empty")
                    .listRowBackground(Color.clear)
            } else {
                ForEach(model.state.history) { record in
                    NavigationLink {
                        SavedDetail(record: record)
                    } label: {
                        SavedSummary(record: record)
                    }
                    .accessibilityIdentifier("saved-week")
                    .accessibilityValue(money(record.expected, record.currency ?? "USD"))
                }
                .onDelete { offsets in
                    model.state.history.remove(atOffsets: offsets)
                }
                if !model.isPro {
                    Button("Unlock unlimited saved weeks") { model.showPaywall(String(localized: "Unlimited saved weeks")) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle("Saved")
    }
}

private struct SavedSummary: View {
    let record: SavedPeriod

    var body: some View {
        let currency = record.currency ?? "USD"
        let day = record.shifts.first?.start ?? record.savedAt
        let start = WorkWeek.start(day, WorkWeek.calendar)
        VStack(alignment: .leading, spacing: 5) {
            Text("Week of \(start.formatted(.dateTime.month(.abbreviated).day().year()))")
                .font(.headline)
            Text(record.ruleSnapshot?.displayName
                 ?? OvertimeRule.builtIn.first(where: { $0.id == record.ruleID })?.displayName
                 ?? record.ruleID)
                .font(.subheadline).foregroundStyle(Palette.muted)
            Text(money(record.expected, currency))
                .font(.system(.title2, design: .rounded, weight: .heavy)).foregroundStyle(Palette.blue)
            if let paid = record.paid {
                switch Compare.check(expected: record.expected, paid: paid) {
                case .matches: Text("Matches your payslip").foregroundStyle(Palette.green)
                case .short(let gap): Text("Short by \(money(gap, currency))").foregroundStyle(Palette.coral)
                case .over(let gap): Text("Paid \(money(gap, currency)) more").foregroundStyle(Palette.ink)
                }
            }
        }
        .font(.subheadline.bold()).padding(.vertical, 6)
    }
}

private struct SavedDetail: View {
    let record: SavedPeriod

    var body: some View {
        let currency = record.currency ?? "USD"
        ScrollView {
            VStack(spacing: 12) {
                Card {
                    SavedSummary(record: record)
                    Divider()
                    LabeledContent("Hourly rate", value: money(record.rate, currency))
                    LabeledContent("Overtime", value: String(localized: "\(decimal(record.overtimeHours)) h"))
                    if let paid = record.paid {
                        LabeledContent("Paid on payslip", value: money(paid, currency))
                    }
                }
                Card {
                    ForEach(record.shifts, id: \.start) { shift in
                        VStack(alignment: .leading, spacing: 4) {
                            let day = shift.start.formatted(.dateTime.weekday().month().day())
                            LabeledContent(day, value: String(localized: "\(decimal(shift.paidHours)) h")).bold()
                            Text(shift.summary(calendar: WorkWeek.calendar))
                                .font(.footnote).foregroundStyle(Palette.muted)
                        }
                    }
                }
                Text("To recalculate, select this week in Calculate. Saving it again replaces the previous result.")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            .padding(16)
        }
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle("Saved week")
        .navigationBarTitleDisplayMode(.inline)
    }
}
