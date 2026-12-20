import SwiftUI

private extension OvertimeRule {
    var isTemplate: Bool { Self.builtIn.contains { $0.id == id } }

    var details: [String] {
        func number(_ n: Double) -> String { n.formatted(.number.precision(.fractionLength(0...4))) }
        var lines: [String] = []
        if !daily.isEmpty {
            let tiers = daily.map {
                String(localized: "\(number($0.after)) h → \(number($0.multiplier))×")
            }.joined(separator: ", ")
            lines.append(String(localized: "Daily \(tiers)"))
        }
        if let weeklyAfter {
            lines.append(String(localized: "Weekly \(number(weeklyAfter)) h → \(number(weeklyMultiplier))×"))
        }
        if seventhDay { lines.append(String(localized: "7th day 1.5×, then 2× after 8 h")) }
        if nightPremium > 0 {
            let window = String(format: "%02d:00–%02d:00", nightStartHour, nightEndHour)
            let premium = nightPremium.formatted(.percent.precision(.fractionLength(0...4)))
            lines.append(String(localized: "Night \(window) +\(premium)"))
        }
        if let holidayMultiplier { lines.append(String(localized: "Holiday \(number(holidayMultiplier))×")) }
        if let monthlyOTAfter {
            lines.append(String(localized: "Monthly OT \(number(monthlyOTAfter)) h → \(number(monthlyOTMultiplier))×"))
        }
        if let monthlyLimit { lines.append(String(localized: "Monthly limit \(number(monthlyLimit)) h")) }
        return lines.isEmpty ? [String(localized: "Regular pay only")] : lines
    }

    var validationError: String? {
        if name.isEmpty || name.count > 60 || name.utf8.count > 1024 ||
            name.rangeOfCharacter(from: .controlCharacters) != nil {
            return String(localized: "Use a single line of 1–60 characters for the rule name.")
        }
        if daily.count > 24 || !daily.allSatisfy({ (0.0...24.0).contains($0.after) }) ||
            !zip(daily, daily.dropFirst()).allSatisfy({ $0.0.after < $0.1.after }) {
            return String(localized: "Enter daily thresholds in increasing order from 0 to 24 hours.")
        }
        let rates = daily.map(\.multiplier) + [weeklyMultiplier, monthlyOTMultiplier, holidayMultiplier ?? 1]
        if !rates.allSatisfy({ (1.0...5.0).contains($0) }) { return String(localized: "Use multipliers from 1 to 5.") }
        if let weeklyAfter, !(0.0...168.0).contains(weeklyAfter) { return String(localized: "Use 0–168 hours per week.") }
        if !(0.0...4.0).contains(nightPremium) { return String(localized: "Use a night premium from 0 to 400%.") }
        if !(0...23).contains(nightStartHour) || !(0...23).contains(nightEndHour) ||
            (nightPremium > 0 && nightStartHour <= nightEndHour) {
            return String(localized: "Choose a night window that crosses midnight, such as 22:00–05:00.")
        }
        if let monthlyOTAfter, !(0.0...744.0).contains(monthlyOTAfter) {
            return String(localized: "Use 0–744 hours for the monthly overtime threshold.")
        }
        if let monthlyLimit, !(monthlyLimit > 0 && monthlyLimit <= 744) {
            return String(localized: "Use a monthly limit greater than 0 and up to 744 hours.")
        }
        return nil
    }
}

struct RulesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var code = ""
    @State private var importError: String?
    @State private var pending: OvertimeRule?
    @FocusState private var enteringCode: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Rules").font(.title.bold())
                    Spacer()
                    if model.isPro {
                        NavigationLink { RuleEditorView(rule: .usFederal, newRule: true) } label: { newRuleLabel }
                    } else {
                        Button { model.showPaywall(String(localized: "Custom rules")) } label: { newRuleLabel }
                    }
                }
                ruleCard(model.state.rule, active: true)
                ForEach(OvertimeRule.builtIn.filter { ["ca", "jp"].contains($0.id) && $0.id != model.state.ruleID }) { rule in
                    ruleCard(rule)
                }
                ForEach(model.state.customRules.filter { $0.id != model.state.ruleID }) { rule in
                    ruleCard(rule)
                }
                importCard
                Text("More templates").font(.headline).padding(.top, 6)
                ForEach(OvertimeRule.builtIn.filter { !["ca", "jp", model.state.ruleID].contains($0.id) }) { rule in
                    ruleCard(rule)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.paper.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .alert("Import this rule?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { rule in
            Button("Import and use") {
                if let match = model.state.customRules.first(where: { existing in
                    var copy = rule
                    copy.id = existing.id
                    return copy == existing
                }) {
                    model.select(match)
                } else {
                    model.state.customRules.append(rule)
                    model.select(rule)
                }
                code = ""
            }
            Button("Cancel", role: .cancel) { }
        } message: { rule in
            Text(([rule.displayName] + rule.details).joined(separator: "\n"))
        }
    }

    private var newRuleLabel: some View {
        Label("Custom rule", systemImage: "plus")
            .font(.subheadline.bold()).foregroundStyle(Palette.blue)
            .frame(minHeight: 44).accessibilityIdentifier("rule-new")
    }

    private func ruleCard(_ rule: OvertimeRule, active: Bool = false) -> some View {
        Card {
            VStack(spacing: 10) {
                NavigationLink {
                    RulePreviewView(rule: rule)
                } label: {
                    HStack(spacing: 10) {
                        if active {
                            Image("rule").resizable().scaledToFit().frame(width: 64, height: 64)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(rule.displayName).font(.headline)
                                if active {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Palette.blue).accessibilityLabel("Selected")
                                } else if !model.canUse(rule) {
                                    Text("Pro").font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Palette.yellow, in: Capsule())
                                }
                            }
                            let tags = rule.isTemplate ? [] : [String(localized: "Custom")]
                            Text((tags + rule.details).joined(separator: " · "))
                                .font(.footnote.weight(.medium)).foregroundStyle(Palette.muted)
                                .multilineTextAlignment(.leading).lineLimit(3)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("rule-\(rule.id)")
                if active || !rule.isTemplate { RuleActions(rule: rule) }
            }
        }
    }

    private var importCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image("share").resizable().scaledToFit().frame(width: 56, height: 56).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Import a rule").font(.headline)
                        Text("Use a coworker’s OT1 code for free.").font(.footnote).foregroundStyle(Palette.muted)
                    }
                }
                HStack {
                    TextField("Paste OT1:…", text: $code).textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().focused($enteringCode)
                        .accessibilityIdentifier("rule-code")
                        .onChange(of: code) { importError = nil }
                        .onSubmit { checkCode() }
                    Button("Import", action: checkCode).buttonStyle(.borderedProminent).foregroundStyle(.white)
                        .disabled(code.isEmpty).accessibilityIdentifier("rule-import")
                }
                if let importError { Text(importError).font(.footnote).foregroundStyle(.red) }
            }
        }
    }

    private func checkCode() {
        enteringCode = false
        guard code.utf8.count <= 16_384, var rule = RuleCode.decode(code) else {
            importError = String(localized: "Paste the full code, including the OT1: prefix.")
            return
        }
        rule.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let error = rule.validationError { importError = error; return }
        pending = rule
    }
}

private struct RuleActions: View {
    @EnvironmentObject private var model: AppModel
    let rule: OvertimeRule
    @State private var qrRule: OvertimeRule?

    var body: some View {
        let shareTitle = String(localized: "Share code")
        let editTitle = rule.isTemplate ? String(localized: "Copy & edit") : String(localized: "Edit")
        HStack(spacing: 10) {
            if model.isPro {
                Button { qrRule = rule } label: { actionLabel(shareTitle, share: true) }
                    .accessibilityIdentifier("rule-share")
                NavigationLink {
                    RuleEditorView(rule: rule)
                } label: { actionLabel(editTitle) }
            } else {
                Button { model.showPaywall(String(localized: "Sharing rule codes")) } label: {
                    actionLabel(shareTitle, share: true)
                }
                Button { model.showPaywall(String(localized: "Custom rules")) } label: {
                    actionLabel(editTitle)
                }
            }
        }
        .buttonStyle(.plain)
        .sheet(item: $qrRule) { RuleShareSheet(rule: $0) }
    }

    private func actionLabel(_ title: String, share: Bool = false) -> some View {
        HStack(spacing: 5) {
            if !model.isPro { Image(systemName: "lock.fill").font(.caption) }
            Text(title)
        }
        .font(.subheadline.bold())
        .foregroundStyle(share ? Palette.ink : Color.white)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(share ? Palette.yellow : Palette.blue, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct RulePreviewView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let rule: OvertimeRule

    var body: some View {
        let current = model.state.allRules.first { $0.id == rule.id } ?? rule
        let allowed = model.canUse(current)
        ScrollView {
            VStack(spacing: 12) {
                if !allowed {
                    StateCard(tone: .yellow, tag: String(localized: "Preview"),
                              title: String(localized: "\(current.displayName) is Pro"),
                              detail: String(localized: "Review the rates below before unlocking all templates."), image: "rule")
                }
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(current.displayName).font(.title2.bold())
                        ForEach(current.details, id: \.self) { line in
                            Divider()
                            Text(line).font(.subheadline.weight(.medium))
                        }
                    }
                }
                PrimaryButton(allowed ? String(localized: "Use this rule") : String(localized: "Unlock with Pro")) {
                    if allowed { model.select(current); dismiss() }
                    else { model.showPaywall(current.displayName) }
                }
                .accessibilityIdentifier("rule-apply")
                if allowed { RuleActions(rule: current) }
            }
            .padding(16)
        }
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle("Rule details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

private struct RuleDraft {
    struct Step: Identifiable {
        let id = UUID()
        var after = ""
        var multiplier = "1.5"
    }

    var rule: OvertimeRule
    var daily: [Step]
    var weeklyAfter: String
    var weeklyRate: String
    var premiumPercent: String
    var holidayRate: String
    var monthlyAfter: String
    var monthlyRate: String
    var monthlyLimit: String

    init(_ source: OvertimeRule) {
        func text(_ value: Double?) -> String {
            guard let value else { return "" }
            let string = String(value)
            return string.hasSuffix(".0") ? String(string.dropLast(2)) : string
        }
        rule = source
        if source.isTemplate {
            rule.id = "custom-" + UUID().uuidString
            rule.name = String(localized: "\(source.displayName) copy")
        }
        daily = source.daily.map { Step(after: text($0.after), multiplier: text($0.multiplier)) }
        weeklyAfter = text(source.weeklyAfter)
        weeklyRate = text(source.weeklyMultiplier)
        premiumPercent = text(source.nightPremium * 100)
        holidayRate = text(source.holidayMultiplier)
        monthlyAfter = text(source.monthlyOTAfter)
        monthlyRate = text(source.monthlyOTMultiplier)
        monthlyLimit = text(source.monthlyLimit)
    }

    var value: OvertimeRule {
        func number(_ text: String) -> Double {
            guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value.isFinite else {
                return -1
            }
            return value
        }
        func optional(_ text: String) -> Double? { text.isEmpty ? nil : number(text) }
        var result = rule
        result.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.daily = daily.map { Tier(after: number($0.after), multiplier: number($0.multiplier)) }
        result.weeklyAfter = optional(weeklyAfter)
        result.weeklyMultiplier = weeklyAfter.isEmpty ? rule.weeklyMultiplier : number(weeklyRate)
        result.nightPremium = (optional(premiumPercent) ?? 0) / 100
        result.holidayMultiplier = optional(holidayRate)
        result.monthlyOTAfter = optional(monthlyAfter)
        result.monthlyOTMultiplier = monthlyAfter.isEmpty ? rule.monthlyOTMultiplier : number(monthlyRate)
        result.monthlyLimit = optional(monthlyLimit)
        return result
    }
}

struct RuleEditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RuleDraft
    private let isCopy: Bool

    init(rule: OvertimeRule, newRule: Bool = false) {
        isCopy = rule.isTemplate
        var draft = RuleDraft(rule)
        if newRule { draft.rule.name = String(localized: "My company") }
        _draft = State(initialValue: draft)
    }

    var body: some View {
        let error = draft.value.validationError
        Form {
            Section("Rule name") {
                TextField("My company", text: $draft.rule.name).accessibilityIdentifier("rule-name")
            }
            dailySection
            Section("Weekly overtime") {
                field(String(localized: "After hours"), $draft.weeklyAfter)
                if !draft.weeklyAfter.isEmpty { field(String(localized: "Multiplier ×"), $draft.weeklyRate) }
            }
            Section("Night and holiday pay") {
                field(String(localized: "Night premium %"), $draft.premiumPercent)
                if draft.value.nightPremium > 0 {
                    hourPicker(String(localized: "Starts at"), $draft.rule.nightStartHour)
                    hourPicker(String(localized: "Ends next day"), $draft.rule.nightEndHour)
                }
                field(String(localized: "Holiday multiplier ×"), $draft.holidayRate)
            }
            Section("Monthly overtime") {
                field(String(localized: "After OT hours"), $draft.monthlyAfter)
                if !draft.monthlyAfter.isEmpty { field(String(localized: "Multiplier ×"), $draft.monthlyRate) }
                field(String(localized: "Limit in hours"), $draft.monthlyLimit)
            }
            Section {
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                PrimaryButton(String(localized: "Save and use"), action: save)
                    .disabled(error != nil)
                    .accessibilityIdentifier("rule-save")
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
        .scrollContentBackground(.hidden)
        .background(Palette.paper.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(isCopy ? String(localized: "New rule") : String(localized: "Edit rule"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private var dailySection: some View {
        Section {
            ForEach($draft.daily) { $step in
                VStack {
                    field(String(localized: "After hours"), $step.after)
                    field(String(localized: "Multiplier ×"), $step.multiplier)
                    Button("Remove tier", role: .destructive) {
                        let id = step.id
                        draft.daily.removeAll { $0.id == id }
                    }
                    .buttonStyle(.borderless).font(.footnote)
                }
            }
            Button("Add daily tier", systemImage: "plus") {
                draft.daily.append(RuleDraft.Step())
            }
            .disabled(draft.daily.count >= 24)
            Toggle("7th day at 1.5×, then 2× after 8 h", isOn: $draft.rule.seventhDay)
        } header: {
            Text("Daily overtime")
        } footer: {
            Text("Enter tiers from lowest to highest. Leave optional fields below blank to turn them off.")
        }
    }

    private func field(_ label: String, _ value: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField("Off", text: value).keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing).monospacedDigit()
                .frame(maxWidth: 112).accessibilityLabel(label)
        }
    }

    private func hourPicker(_ label: String, _ hour: Binding<Int>) -> some View {
        Picker(label, selection: hour) {
            ForEach(0..<24, id: \.self) { hour in
                Text(String(format: "%02d:00", hour)).tag(hour)
            }
        }
    }

    private func save() {
        guard model.isPro else { model.showPaywall(String(localized: "Custom rules")); return }
        let rule = draft.value
        guard rule.validationError == nil else { return }
        if let index = model.state.customRules.firstIndex(where: { $0.id == rule.id }) {
            model.state.customRules[index] = rule
        } else {
            model.state.customRules.append(rule)
        }
        model.select(rule)
        dismiss()
    }
}
