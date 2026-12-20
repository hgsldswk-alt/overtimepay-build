import SwiftUI
import UIKit

struct BreakdownView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var editing: Bool
    @State private var draft: String?
    @State private var pdf: DetailPDF?
    @State private var exportFailed = false
    @State private var feedback = ""

    var body: some View {
        let report = BreakdownReport(week: model.week, paid: model.paid, calendar: model.calendar)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(report.period).font(.headline)
                    Text(report.ruleAndRate).font(.subheadline).foregroundStyle(Palette.muted)
                }
                VStack(spacing: 6) {
                    ForEach(report.lines) { line in tierPill(line) }
                }
                payslip(report)
                if !invalid { comparison(report) }
                actions(report).disabled(invalid || report.lines.isEmpty)
                dailyDetails(report)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(Palette.ink)
        .background(Palette.paper)
        .navigationTitle("Breakdown")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editing = false }
            }
        }
        .onChange(of: editing) { _, focused in
            if !focused, !invalid { draft = nil }
        }
        .sheet(item: $pdf) { document in
            PDFShareSheet(document: document)
                .onDisappear { try? FileManager.default.removeItem(at: document.url) }
        }
        .alert("Couldn’t create the PDF", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try again or copy the text instead.")
        }
    }

    private func tierPill(_ line: BreakdownReport.Line) -> some View {
        let tint: Color
        switch line.id {
        case .regular: tint = Palette.blue.opacity(0.11)
        case .overtime(let factor): tint = Palette.yellow.opacity(factor >= 2 ? 0.55 : 0.32)
        case .holiday: tint = Palette.green.opacity(0.16)
        case .night: tint = Palette.coral.opacity(0.20)
        }
        let amount = "\(line.hours) · \(line.amount)"
        return ViewThatFits(in: .horizontal) {
            HStack {
                Text(line.title).fixedSize()
                Spacer(minLength: 6)
                Text(amount).fixedSize()
            }
            VStack(alignment: .leading) { Text(line.title); Text(amount) }
        }
        .font(.subheadline.bold().monospacedDigit())
        .foregroundStyle(line.id == .regular ? Palette.blue : Palette.ink)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var paidText: Binding<String> {
        Binding(get: {
            draft ?? model.paid?.formatted(.number.grouping(.never).precision(.fractionLength(2))) ?? ""
        }, set: { text in
            draft = text
            if text.isEmpty { model.paid = nil }
            else if let value = parseAmount(text) { model.paid = value }
        })
    }

    private func parseAmount(_ text: String) -> Double? {
        guard text.count <= 16 else { return nil }
        let separator = Locale.current.decimalSeparator ?? "."
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: separator, with: ".")
        let parts = normalized.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.count < 2 || parts[1].count <= 2,
              normalized.unicodeScalars.allSatisfy({ $0 == "." || CharacterSet.decimalDigits.contains($0) })
        else { return nil }
        let digits = normalized.map { char in char.wholeNumberValue.map { String($0) } ?? "." }.joined()
        return Double(digits)
    }

    private var invalid: Bool {
        guard let draft, !draft.isEmpty else { return false }
        return parseAmount(draft) == nil
    }

    private func payslip(_ report: BreakdownReport) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                Text("Total gross").font(.caption.bold()).foregroundStyle(Palette.muted)
                Text(report.gross)
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .accessibilityIdentifier("gross-total")
                Divider().padding(.vertical, 4)
                Text("Paid on payslip").font(.caption.bold()).foregroundStyle(Palette.muted)
                HStack {
                    Text(report.currency).font(.subheadline.bold()).foregroundStyle(Palette.muted)
                    TextField("Gross before tax", text: paidText)
                        .keyboardType(.decimalPad)
                        .focused($editing)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .accessibilityLabel("Paid on payslip")
                        .accessibilityIdentifier("payslip")
                    if editing || invalid {
                        Button { paidText.wrappedValue = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.muted)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Clear payslip amount")
                    }
                }
                .frame(minHeight: 44)
                if invalid {
                    Text("Enter a positive amount or zero with up to two decimal places.")
                        .font(.footnote).foregroundStyle(Palette.coral)
                }
            }
        }
    }

    @ViewBuilder
    private func comparison(_ report: BreakdownReport) -> some View {
        switch report.comparison {
        case .short:
            StateCard(tone: .coral, tag: String(localized: "Payslip check"), title: report.resultTitle,
                      detail: String(localized: "Review the hours and share the detail PDF with payroll."), image: "short")
                .accessibilityIdentifier("compare-short")
        case .over:
            StateCard(tone: .yellow, tag: String(localized: "Payslip check"), title: report.resultTitle,
                      detail: String(localized: "Check the rule and any extra allowances on your payslip."), image: "overPaid")
                .accessibilityIdentifier("compare-over")
        case .matches:
            StateCard(tone: .green, tag: String(localized: "Payslip check"), title: report.resultTitle,
                      detail: String(localized: "The gross amounts agree to the cent."), image: "matches")
                .accessibilityIdentifier("compare-matches")
        case nil: EmptyView()
        }
    }

    private func actions(_ report: BreakdownReport) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                PrimaryButton(String(localized: "Detail PDF")) {
                    editing = false
                    guard model.isPro else { model.showPaywall(String(localized: "Detail PDF"), style: .pdf); return }
                    do { pdf = try DetailPDF(report: report) }
                    catch { exportFailed = true }
                }
                .accessibilityIdentifier("detail-pdf")
                ShareLink(item: report.text) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(.headline).foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Palette.yellow, in: RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityIdentifier("share-text")
            }
            HStack {
                Button {
                    editing = false
                    if model.savePeriod() { feedback = String(localized: "Saved to history") }
                } label: {
                    Label("Save week", systemImage: "bookmark")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("save-period")
                Button {
                    UIPasteboard.general.string = report.text
                    feedback = String(localized: "Copied to clipboard")
                } label: {
                    Label("Copy text", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("copy-text")
            }
            .font(.subheadline.bold()).foregroundStyle(Palette.blue)
            if !feedback.isEmpty {
                Text(feedback).font(.footnote.bold()).foregroundStyle(Palette.green)
                    .task(id: feedback) {
                        try? await Task.sleep(for: .seconds(2))
                        if !Task.isCancelled { feedback = "" }
                    }
            }
        }
    }

    private func dailyDetails(_ report: BreakdownReport) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("By day").font(.headline)
                ForEach(report.days) { day in
                    Divider()
                    if day.lines.isEmpty {
                        LabeledContent(day.date, value: day.shift).foregroundStyle(Palette.muted)
                    } else {
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(day.lines) { line in
                                    VStack(alignment: .leading, spacing: 2) {
                                        LabeledContent(line.title, value: line.amount).bold()
                                        Text(line.formula).font(.caption).foregroundStyle(Palette.muted)
                                    }
                                }
                            }
                            .padding(.vertical, 6)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                LabeledContent(day.date, value: day.total).bold()
                                Text(day.shift).font(.caption).foregroundStyle(Palette.muted)
                            }
                            .frame(minHeight: 44)
                        }
                    }
                }
                Text(report.note).font(.footnote).foregroundStyle(Palette.muted)
            }
            .font(.subheadline.monospacedDigit())
        }
    }
}
