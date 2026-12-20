import StoreKit
import SwiftUI

extension AppModel {
    private func setPro(_ unlocked: Bool) {
        if unlocked != isPro {
            var updated = state
            updated.purchasedPro = unlocked
            if !unlocked && !Launch.freeRules.contains(updated.ruleID) &&
                !updated.customRules.contains(where: { $0.id == updated.ruleID }) {
                updated.ruleID = OvertimeRule.usFederal.id
                updated.draftRule = nil
            }
            state = updated
        }
        if unlocked { paywall = nil }
    }

    @discardableResult
    func refreshEntitlement() async -> Bool {
        guard !isolated else { return false }
        for await result in StoreKit.Transaction.currentEntitlements {
            switch result {
            case .verified(let transaction) where transaction.productID == Launch.proID:
                setPro(transaction.revocationDate == nil)
                return true
            case .unverified(let transaction, _) where transaction.productID == Launch.proID:
                return false
            default: continue
            }
        }
        guard !Task.isCancelled else { return false }
        setPro(false)
        return true
    }

    func monitorPurchases() async {
        guard !isolated else { return }
        for await result in StoreKit.Transaction.updates {
            if case .verified(let transaction) = result, transaction.productID == Launch.proID {
                setPro(transaction.revocationDate == nil)
                await transaction.finish()
            }
        }
    }

    func restore() async -> String {
        guard !isolated else { return String(localized: "No purchase to restore in this demo.") }
        do {
            try await AppStore.sync()
            guard await refreshEntitlement() else { return String(localized: "Couldn’t verify the purchase. Try again.") }
            return isPro ? String(localized: "Purchase restored.") : String(localized: "No Pro purchase was found.")
        } catch {
            return String(localized: "Couldn’t restore your purchase. Please try again.")
        }
    }

    func purchase(_ product: Product) async throws -> String? {
        guard !isolated, product.id == Launch.proID, product.type == .nonConsumable else {
            throw StoreKitError.notAvailableInStorefront
        }
        switch try await product.purchase() {
        case .success(.verified(let transaction)):
            guard transaction.productID == Launch.proID else { return String(localized: "Couldn’t verify this product.") }
            setPro(transaction.revocationDate == nil)
            await transaction.finish()
            return isPro ? nil : String(localized: "Unable to confirm Pro. Try Restore purchase.")
        case .success(.unverified):
            return String(localized: "Couldn’t verify the purchase. Try Restore purchase.")
        case .pending:
            return String(localized: "Waiting for purchase approval.")
        case .userCancelled:
            return nil
        @unknown default:
            return String(localized: "Check your purchase with Restore purchase.")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var restoring = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Settings").font(.title.weight(.heavy))
                Card {
                    if model.isPro {
                        Label("Overtime Pay Pro", systemImage: "checkmark.seal.fill")
                            .font(.headline).foregroundStyle(Palette.green)
                        Text("All features unlocked.").font(.subheadline)
                    } else {
                        PrimaryButton(String(localized: "Overtime Pay Pro")) {
                            model.showPaywall(String(localized: "Overtime Pay Pro"), style: .overview)
                        }
                            .accessibilityIdentifier("settings-pro")
                        Text("Save up to \(Launch.freeHistory) weeks for free. Pro is a one-time purchase.")
                            .font(.footnote).foregroundStyle(Palette.muted)
                    }
                    Button(restoring ? String(localized: "Restoring…") : String(localized: "Restore purchase")) {
                        restoring = true
                        Task {
                            message = await model.restore()
                            restoring = false
                        }
                    }
                    .frame(minHeight: 44).disabled(restoring).accessibilityIdentifier("settings-restore")
                    if let message { Text(message).font(.footnote) }
                }
                Card {
                    Picker("Currency", selection: $model.state.currency) {
                        ForEach(["USD", "JPY", "GBP", "CAD", "AUD", "TWD", "EUR", "CNY"], id: \.self) {
                            Text($0).tag($0)
                        }
                    }.pickerStyle(.menu)
                    Text("Changing the currency does not convert amounts.").font(.footnote).foregroundStyle(Palette.muted)
                    Divider()
                    LabeledContent("Time zone", value: model.calendar.timeZone.identifier)
                    LabeledContent("Week", value: String(localized: "Sunday – Saturday"))
                    LabeledContent("Language", value: String(localized: "English"))
                }
                .font(.subheadline)
                Card {
                    Text("About these estimates").font(.headline)
                    Text("Not legal advice. Compare gross pay before taxes and deductions. Check your agreement and local rules before relying on a result.")
                    Text("Templates simplify overtime rules. Examples include FLSA (29 CFR Part 778), California Labor Code §510 and Japan’s Labor Standards Act (Articles 36 and 37).")
                    Text("Shifts follow device time and count toward their start date. Monthly totals include saved weeks and the open draft under the same rule. Night premiums use clock times before breaks.")
                    Divider()
                    Text("Your data stays on this device unless you share it. No accounts, ads or analytics.")
                }
                .font(.footnote).foregroundStyle(Palette.muted)
                Card {
                    Link(destination: URL(string: "mailto:2522855586@qq.com?subject=Overtime%20Pay")!) {
                        Label("Send feedback", systemImage: "envelope").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("settings-feedback")
                }
            }
            .padding(16)
        }
        .background(Palette.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct PaywallView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let request: PaywallRequest
    @State private var product: Product?
    @State private var busy = false
    @State private var failed = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2).foregroundStyle(Palette.muted).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close").accessibilityIdentifier("paywall-close")
                }
                if request.style == .overview {
                    Image("pdf").resizable().scaledToFit().frame(width: 128, height: 128)
                        .accessibilityHidden(true)
                } else {
                    StateCard(tone: .yellow, tag: String(localized: "Pro feature"), title: request.feature,
                              detail: request.style == .pdf ? String(localized: "Share dates, shifts, tiers and your payslip comparison.") : String(localized: "Included with a one-time purchase."),
                              image: request.style == .pdf ? "pdf" : "rule")
                }
                Text("Overtime Pay Pro").font(.title.weight(.heavy))
                Text("One purchase. Yours forever.").foregroundStyle(Palette.muted).padding(.bottom, 6)
                featureRow("slider.horizontal.3", Palette.blue, String(localized: "All \(OvertimeRule.builtIn.count) templates and custom rules"))
                featureRow("doc.text", Palette.coral, String(localized: "Detailed PDF for payroll"))
                featureRow("clock", Palette.rgb(0xAD820B), String(localized: "Monthly overtime limits"))
                featureRow("square.and.arrow.up", Palette.green, String(localized: "Share rule codes with coworkers"))
                featureRow("bookmark", Palette.blue2, String(localized: "Unlimited saved weeks"))
                if failed {
                    StateCard(tone: .coral, tag: String(localized: "Purchase"), title: String(localized: "Purchase didn't go through."),
                              detail: String(localized: "You weren't charged. Try again or restore a purchase."), image: "pdf")
                        .accessibilityIdentifier("purchase-failed")
                }
                if let message { Text(message).font(.subheadline).multilineTextAlignment(.center) }
                PrimaryButton(purchaseTitle) {
                    busy = true
                    failed = false
                    message = nil
                    Task {
                        defer { busy = false }
                        if product == nil { await loadProduct() }
                        guard let product else { failed = true; return }
                        do { message = try await model.purchase(product) }
                        catch StoreKitError.userCancelled { return }
                        catch { failed = true }
                    }
                }
                .disabled(busy).accessibilityIdentifier("paywall-buy")
                Text("No subscription · No ads").font(.footnote).foregroundStyle(Palette.muted)
                Button(String(localized: "Restore purchase")) {
                    busy = true
                    failed = false
                    Task {
                        message = await model.restore()
                        busy = false
                    }
                }
                .disabled(busy).frame(minHeight: 44).accessibilityIdentifier("paywall-restore")
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .background(LinearGradient(colors: [Palette.rgb(0xFFF8DE), Palette.paper],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .task { await loadProduct() }
    }

    private var purchaseTitle: String {
        if busy { return String(localized: "Please wait…") }
        guard let product else { return String(localized: "Unlock Pro") }
        return String(localized: "Unlock for \(product.displayPrice)")
    }

    private func loadProduct() async {
        guard !model.isolated else { return }
        product = try? await Product.products(for: [Launch.proID]).first
    }

    private func featureRow(_ symbol: String, _ tint: Color, _ title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.white).frame(width: 34, height: 34)
                .background(tint, in: RoundedRectangle(cornerRadius: 10))
            Text(title).font(.subheadline.bold())
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
    }
}
