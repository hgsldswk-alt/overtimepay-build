import SwiftUI
import WidgetKit
import StoreKit

@main
struct OvertimePayApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            TabView(selection: $model.tab) {
                NavigationStack { CalculateView() }
                    .tabItem { Label("Calculate", systemImage: "chart.bar.fill") }.tag(AppTab.calculate)
                NavigationStack { SavedView() }
                    .tabItem { Label("Saved", systemImage: "bookmark.fill") }.tag(AppTab.saved)
                NavigationStack { RulesView() }
                    .tabItem { Label("Rules", systemImage: "slider.horizontal.3") }.tag(AppTab.rules)
                NavigationStack { SettingsView() }
                    .tabItem { Label("Settings", systemImage: "gearshape") }.tag(AppTab.settings)
            }
            .sheet(item: $model.paywall) { request in
                PaywallView(request: request)
            }
            .environmentObject(model)
            .tint(Palette.blue)
            .preferredColorScheme(.light)
            .sheet(item: $model.milestone) { MilestoneSheet(weeks: $0.id).environmentObject(model) }
            .alert("Import this rule?", isPresented: Binding(
                get: { model.linkedRule != nil }, set: { if !$0 { model.linkedRule = nil } }
            ), presenting: model.linkedRule) { rule in
                Button("Import and use") { model.importLinked(rule) }
                Button("Cancel", role: .cancel) { }
            } message: { rule in Text(rule.displayName) }
            .onOpenURL { model.open($0) }
            .task { await model.monitorPurchases() }
            .task { _ = await model.refreshEntitlement() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                model.objectWillChange.send()
            }
        }
    }
}

extension OvertimeRule {
    var displayName: String {
        switch id {
        case Self.usFederal.id: String(localized: "US Federal")
        case Self.california.id: String(localized: "California")
        case Self.japan.id: String(localized: "Japan")
        case Self.ontario.id: String(localized: "Canada · Ontario")
        case Self.australia.id: String(localized: "Australia (award, simple)")
        case Self.taiwan.id: String(localized: "Taiwan")
        case Self.uk.id: String(localized: "UK (contract rate)")
        default: name
        }
    }
}

enum AppTab { case calculate, saved, rules, settings }

struct PaywallRequest: Identifiable {
    let id = UUID()
    enum Style { case overview, pdf, feature }
    let feature: String
    let style: Style
}

@MainActor
final class AppModel: ObservableObject {
    @Published var tab = AppTab.calculate
    @Published var paywall: PaywallRequest?
    @Published var milestone: MilestoneID?
    @Published var linkedRule: OvertimeRule?
    @Published var state: AppState {
        didSet {
            guard !isolated else { return }
            StateStore.save(state)
            if state.draftPaid == oldValue.draftPaid || state.shifts != oldValue.shifts {
                WidgetCenter.shared.reloadTimelines(ofKind: "OvertimeWidget")
            }
        }
    }
    let isolated: Bool
    var calendar: Calendar { WorkWeek.calendar }
    var date: Date { state.draftDate(now: Date()) }
    var week: WeekSummary { WeekSummary(state: state, date: date, calendar: calendar) }
    var isPro: Bool { state.purchasedPro }
    var paid: Double? {
        get { state.draftPaid }
        set { state.draftPaid = newValue }
    }

    init() {
        let args = ProcessInfo.processInfo.arguments
        let demo = args.contains("-sample")
        let pro = args.contains("-pro")
        let testing = args.contains("-ui-testing")
        isolated = testing || demo || pro
        var initial = isolated ? AppState() : StateStore.load()
        if demo { initial = .sample(now: Date()) }
        if pro { initial.purchasedPro = true }
        state = initial
    }

    func canUse(_ rule: OvertimeRule) -> Bool {
        isPro || Launch.freeRules.contains(rule.id) || state.customRules.contains { $0.id == rule.id }
    }

    func select(_ rule: OvertimeRule) {
        guard canUse(rule) else { showPaywall(rule.displayName); return }
        var next = state
        next.draftRule = nil
        next.ruleID = rule.id
        state = next
    }

    func open(_ url: URL) {
        guard url.scheme == "overtimepay",
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "c" })?.value,
              let rule = RuleCode.decode(c) else { return }
        tab = .rules
        linkedRule = rule
    }

    func importLinked(_ rule: OvertimeRule) {
        if let same = state.customRules.first(where: { existing in
            var copy = rule
            copy.id = existing.id
            return copy == existing
        }) {
            select(same)
        } else {
            state.customRules.append(rule)
            select(rule)
        }
        linkedRule = nil
    }

    func askReviewIfDue(_ request: RequestReviewAction) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let key = "reviewAsked." + version
        guard !isolated, state.history.count >= 3, !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        request()
    }

    func showPaywall(_ feature: String, style: PaywallRequest.Style = .feature) {
        paywall = PaywallRequest(feature: feature, style: style)
    }

    func updateShifts(_ shifts: [Shift], for date: Date) {
        var next = state
        next.selectedDate = date
        next.shifts = shifts
        if shifts.isEmpty { next.draftPaid = nil }
        state = next
    }

    func savePeriod() -> Bool {
        guard !state.shifts.isEmpty, state.rate > 0 else { return false }
        let current = week
        let prior = state.savedWeek(containing: current.start, calendar: calendar)
        guard prior != nil || isPro || state.history.count < Launch.freeHistory else {
            showPaywall(String(localized: "Unlimited saved weeks"))
            return false
        }
        let period = SavedPeriod(id: prior?.id ?? UUID(), ruleID: state.ruleID, rate: state.rate,
                                 shifts: state.shifts, paid: paid,
                                 expected: current.total.pay(rate: state.rate, rule: state.rule),
                                 overtimeHours: current.total.overtimeHours,
                                 currency: state.currency, ruleSnapshot: state.rule)
        var next = state
        next.history.removeAll { $0.id == period.id }
        next.history.insert(period, at: 0)
        if prior == nil, let m = Viral.milestone(saved: next.history.count, lastShown: next.lastMilestone) {
            next.lastMilestone = m
            milestone = MilestoneID(id: m)
        }
        state = next
        return true
    }

    var unsaved: Bool {
        let old = state.savedWeek(containing: date, calendar: calendar)
        if state.shifts.isEmpty && old == nil { return false }
        return old?.shifts != state.shifts || old?.paid != paid || old?.rate != state.rate ||
               old?.currency != state.currency || old?.ruleSnapshot != state.rule
    }

    func openWeek(_ date: Date) {
        var next = state
        let record = state.savedWeek(containing: date, calendar: calendar)
        next.draftRule = nil
        if let record {
            let rule = record.ruleSnapshot ?? state.allRules.first { $0.id == record.ruleID } ?? state.rule
            guard canUse(rule) else { showPaywall(rule.displayName); return }
            next.ruleID = rule.id
            next.draftRule = record.ruleSnapshot
            next.rate = record.rate
            next.currency = record.currency ?? state.currency
        }
        next.selectedDate = date
        next.shifts = record?.shifts ?? []
        next.draftPaid = record?.paid
        state = next
    }
}

extension AppState {
    static func sample(now: Date) -> AppState {
        let cal = WorkWeek.calendar
        let sunday = WorkWeek.start(now, cal)
        var sample = AppState()
        var crew = OvertimeRule.california
        crew.id = "custom-night"
        crew.name = String(localized: "Night crew")
        crew.nightPremium = 0.25
        sample.customRules = [crew]
        sample.ruleID = crew.id
        sample.selectedDate = now
        let hours = [(1, 9, 19), (2, 9, 18), (3, 7, 21), (4, 9, 17), (5, 17, 25), (6, 10, 13)]
        sample.shifts = hours.compactMap { day, from, to in
            guard let start = cal.date(byAdding: .day, value: day, to: sunday),
                  let clockIn = cal.date(bySettingHour: from, minute: 0, second: 0, of: start),
                  let end = cal.date(byAdding: .day, value: to / 24, to: start),
                  let clockOut = cal.date(bySettingHour: to % 24, minute: 0, second: 0, of: end)
            else { return nil }
            return Shift(start: clockIn, end: clockOut)
        }
        let gross = OvertimeEngine.week(sample.shifts, rule: crew, calendar: cal).pay(rate: sample.rate, rule: crew)
        sample.draftPaid = gross - 52.50
        return sample
    }
}
