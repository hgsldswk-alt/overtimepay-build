import SwiftUI
import WidgetKit

private struct OvertimeEntry: TimelineEntry {
    let date: Date
    let pay: String
    let weekHours: Double
    let monthHours: Double
    let limit: Double?
    let limitLocked: Bool
}

private struct OvertimeProvider: TimelineProvider {
    func placeholder(in context: Context) -> OvertimeEntry {
        OvertimeEntry(date: Date(), pay: money(375, AppState().currency), weekHours: 10,
                      monthHours: 38, limit: 45, limitLocked: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (OvertimeEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(Date(), state: StateStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<OvertimeEntry>) -> Void) {
        let now = Date()
        let state = StateStore.load()
        var entries = [entry(now, state: state)]
        if let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end {
            entries.append(entry(midnight, state: state))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func entry(_ date: Date, state: AppState) -> OvertimeEntry {
        let week = WeekSummary(state: state, date: date)
        let pay = week.total.overtimePay(rate: week.rate, rule: week.rule)
        let limit = week.rule.monthlyLimit
        return OvertimeEntry(date: date, pay: money(pay, week.currency),
                             weekHours: week.total.overtimeHours, monthHours: week.monthHours,
                             limit: state.purchasedPro ? limit : nil,
                             limitLocked: !state.purchasedPro && limit != nil)
    }
}

private struct OvertimeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: OvertimeEntry

    private let yellow = Color(red: 246/255, green: 211/255, blue: 101/255)
    private let coral = Color(red: 232/255, green: 105/255, blue: 44/255)

    var body: some View {
        Group {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 4) {
                    weekly
                    Spacer(minLength: 0)
                    monthly
                }
            } else {
                HStack(spacing: 14) {
                    weekly.frame(maxWidth: .infinity, alignment: .leading)
                    Rectangle().fill(.white.opacity(0.25)).frame(width: 1)
                    monthly.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 43/255, green: 76/255, blue: 155/255),
                                    Color(red: 58/255, green: 98/255, blue: 189/255)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var weekly: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label("This week · OT", systemImage: "clock").font(.caption.bold())
            Text(entry.pay)
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .foregroundStyle(yellow)
                .privacySensitive()
            if family == .systemMedium {
                Text("\(decimal(entry.weekHours)) h overtime").font(.caption).privacySensitive()
            }
        }
    }

    private var monthly: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("This month · OT").font(.caption.bold())
            if let limit = entry.limit, limit > 0 {
                Text("\(decimal(entry.monthHours)) / \(decimal(limit)) h").font(.subheadline.bold())
                ProgressView(value: min(max(entry.monthHours, 0), limit), total: limit)
                    .tint(entry.monthHours > limit ? coral : yellow)
                    .accessibilityLabel("Monthly overtime limit")
                if family == .systemMedium {
                    let left = limit - entry.monthHours
                    Text(left < 0 ? String(localized: "\(decimal(abs(left))) h over")
                                  : String(localized: "\(decimal(left)) h left")).font(.caption)
                }
            } else {
                Text("\(decimal(entry.monthHours)) h").font(.subheadline.bold())
                Text(entry.limitLocked ? String(localized: "Limits with Pro") : String(localized: "No limit set")).font(.caption2)
            }
        }
        .privacySensitive()
    }
}

@main
struct OvertimeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OvertimeWidget", provider: OvertimeProvider()) { entry in
            OvertimeWidgetView(entry: entry)
        }
        .configurationDisplayName("Overtime Pay")
        .description("See this week’s overtime pay and your monthly overtime hours.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
