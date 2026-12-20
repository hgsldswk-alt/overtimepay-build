import SwiftUI
import StoreKit
import CoreImage.CIFilterBuiltins

enum Viral {
    static let hashtag = "#OvertimePay"
    static let milestones = [1, 5, 10, 25]

    static func link(for rule: OvertimeRule) -> URL {
        var c = URLComponents(); c.scheme = "overtimepay"; c.host = "rule"
        c.queryItems = [URLQueryItem(name: "c", value: RuleCode.encode(rule))]
        return c.url!
    }

    static func shareText(_ rule: OvertimeRule) -> String {
        let message = String(localized: "\(rule.displayName) overtime rule for Overtime Pay \(hashtag)")
        return message + "\n" + link(for: rule).absoluteString
    }

    static func qr(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8); f.correctionLevel = "L"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    static func milestone(saved: Int, lastShown: Int?) -> Int? {
        guard milestones.contains(saved), saved > (lastShown ?? 0) else { return nil }
        return saved
    }
}

struct MilestoneID: Identifiable { let id: Int }

struct RuleQRCard: View {
    let rule: OvertimeRule
    var body: some View {
        VStack(spacing: 8) {
            Text(rule.displayName).font(.headline).foregroundStyle(Palette.ink)
            if let img = Viral.qr(Viral.link(for: rule).absoluteString) {
                Image(uiImage: img).interpolation(.none).resizable().frame(width: 150, height: 150)
            }
            Text("Scan to import · \(Viral.hashtag)").font(.caption).foregroundStyle(Palette.muted)
        }
        .padding(18).frame(width: 260)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 20))
    }
}

struct RuleShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    let rule: OvertimeRule
    var body: some View {
        let card = RuleQRCard(rule: rule)
        VStack(spacing: 16) {
            card
            if let img = ImageRenderer(content: card).uiImage {
                ShareLink(item: Image(uiImage: img), message: Text(Viral.shareText(rule)),
                          preview: SharePreview(rule.displayName, image: Image(uiImage: img))) {
                    Label("Share QR card", systemImage: "qrcode").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).accessibilityIdentifier("rule-share-qr")
            }
            ShareLink(item: Viral.shareText(rule)) { Label("Share link", systemImage: "link") }
                .accessibilityIdentifier("rule-share-link")
            Button("Done") { dismiss() }
        }
        .padding(20)
        .background(Palette.paper.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}

struct MilestoneCard: View {
    let weeks: Int
    let overtimeHours: Double
    let showHours: Bool
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "rosette").font(.system(size: 54)).foregroundStyle(Palette.gold)
            Text(weeks == 1 ? String(localized: "First week checked") : String(localized: "\(weeks) weeks checked"))
                .font(.system(size: 26, weight: .heavy, design: .rounded)).foregroundStyle(Palette.blue)
            if showHours {
                Text("\(overtimeHours.formatted(.number.precision(.fractionLength(0...1)))) h overtime tracked")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
            }
            Text("Know your overtime pay \(Viral.hashtag)").font(.footnote).foregroundStyle(Palette.muted)
        }
        .padding(22).frame(width: 300)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 24))
    }
}

struct MilestoneSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.requestReview) private var requestReview
    let weeks: Int
    @State private var showHours = false
    var body: some View {
        let hours = model.state.history.reduce(0) { $0 + $1.overtimeHours }
        let card = MilestoneCard(weeks: weeks, overtimeHours: hours, showHours: showHours)
        VStack(spacing: 16) {
            card
            Toggle("Show hours on card", isOn: $showHours).accessibilityIdentifier("milestone-hours")
            if let img = ImageRenderer(content: card).uiImage {
                ShareLink(item: Image(uiImage: img), preview: SharePreview("Overtime Pay", image: Image(uiImage: img))) {
                    Label("Share card", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).accessibilityIdentifier("milestone-share")
            }
            Button("Done") { dismiss() }.accessibilityIdentifier("milestone-done")
        }
        .padding(20)
        .onAppear { model.askReviewIfDue(requestReview) }
    }
}
