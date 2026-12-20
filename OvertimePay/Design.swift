import SwiftUI

enum Palette {
    static func rgb(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
              blue: Double(hex & 255) / 255)
    }
    static let blue = rgb(0x2B4C9B)
    static let blue2 = rgb(0x3A62BD)
    static let yellow = rgb(0xF6D365)
    static let coral = rgb(0xE8692C)
    static let paper = rgb(0xF5F3EE)
    static let ink = rgb(0x1E2430)
    static let muted = rgb(0x646B78)
    static let line = rgb(0xE6E1D6)
    static let green = rgb(0x3F7D4E)
    static let gold = rgb(0xE3B93A)
}

struct Card<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(.white, in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: Palette.ink.opacity(0.07), radius: 6, y: 4)
    }
}

struct PrimaryButton: View {
    let title: String
    let color: Color
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, color: Color = Palette.blue, action: @escaping () -> Void) {
        self.title = title
        self.color = color
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline.weight(.bold)).multilineTextAlignment(.center)
                .foregroundStyle(color == Palette.yellow ? Palette.ink : Color.white)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(color, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.52)
    }
}

struct StateCard: View {
    enum Tone {
        case white, blue, green, yellow, coral

        var colors: [Color] {
            switch self {
            case .white: [.white, .white]
            case .blue: [Palette.blue, Palette.blue2]
            case .green: [Palette.green, Palette.rgb(0x488453)]
            case .yellow: [Palette.rgb(0xF2C94C), Palette.yellow]
            case .coral: [Palette.rgb(0xC74716), Palette.coral]
            }
        }

        var text: Color { self == .white || self == .yellow ? Palette.ink : .white }
    }

    let tone: Tone
    let tag: String
    let title: String
    let detail: String
    let image: String
    var tiers: Breakdown? = nil
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: tiers == nil ? 18 : 22)
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 4) {
                    if tiers != nil {
                        Text(tag).font(.subheadline).opacity(0.9)
                        Text(title)
                            .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                            .foregroundStyle(Palette.rgb(0xFFE58F))
                            .lineLimit(1).minimumScaleFactor(0.56)
                    } else {
                        Text(tag).font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(tone.text.opacity(0.12), in: Capsule())
                        Text(title).font(.headline.weight(.bold))
                    }
                    Text(detail).font(.footnote).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !size.isAccessibilitySize {
                    let width: CGFloat = tiers == nil ? 78 : 96
                    Image(image).resizable().scaledToFit()
                        .frame(width: width, height: width).accessibilityHidden(true)
                }
            }
            if let tiers { TierBar(total: tiers) }
        }
        .foregroundStyle(tone.text)
        .padding(14)
        .background(LinearGradient(colors: tone.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: shape)
        .overlay {
            if tone == .white {
                shape.strokeBorder(Palette.rgb(0xDCD3BE), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
        }
        .shadow(color: (tiers == nil ? Palette.ink : Palette.blue).opacity(tiers == nil ? 0.07 : 0.23),
                radius: tiers == nil ? 6 : 10, y: tiers == nil ? 4 : 8)
        .accessibilityElement(children: .combine)
    }
}

private struct TierBar: View {
    let total: Breakdown

    private struct Segment {
        let hours: Double
        let color: Color
        let label: String
    }

    private var segments: [Segment] {
        var items = [Segment(hours: total.regular, color: .white.opacity(0.2),
                             label: String(localized: "\(decimal(total.regular))h"))]
        for (index, m) in total.byMultiplier.keys.sorted().enumerated() {
            items.append(Segment(hours: total.byMultiplier[m] ?? 0,
                                 color: index.isMultiple(of: 2) ? Palette.yellow : Palette.gold,
                                 label: String(localized: "\(decimal(m))×")))
        }
        items.append(Segment(hours: total.holidayHours, color: Palette.rgb(0xF8E7B8), label: String(localized: "Holiday")))
        return items.filter { $0.hours > 0 }
    }

    var body: some View {
        let items = segments
        let sum = items.reduce(0.0) { $0 + $1.hours }
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    let width = geo.size.width * CGFloat(item.hours / max(0.001, sum))
                    item.color.frame(width: width)
                        .overlay {
                            if width >= 34 {
                                Text(item.label).font(.caption.bold())
                                    .lineLimit(1).minimumScaleFactor(0.75)
                                    .foregroundStyle(item.color == Palette.yellow || item.color == Palette.gold ||
                                        item.color == Palette.rgb(0xF8E7B8) ? Palette.ink : .white)
                            }
                        }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if total.nightHours > 0 {
                    Palette.coral.frame(width: geo.size.width * CGFloat(min(1, total.nightHours / max(0.001, sum))),
                                        height: 5)
                }
            }
        }
        .frame(height: 30).clipShape(RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
    }
}
