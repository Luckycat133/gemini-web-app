import SwiftUI

struct SectionCard<HeaderTrailing: View, Content: View>: View {
    let title: String
    let subtitle: String?
    let fillHeight: Bool
    @ViewBuilder let trailing: () -> HeaderTrailing
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    init(
        title: String,
        subtitle: String? = nil,
        fillHeight: Bool = false,
        @ViewBuilder trailing: @escaping () -> HeaderTrailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.fillHeight = fillHeight
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(palette.textPrimary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.system(size: 12.5)).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                trailing()
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: colorScheme == .dark ? 10 : 6, x: 0, y: colorScheme == .dark ? 3 : 2)
        )
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.cardBorderGradient, lineWidth: 0.75))
    }
}

struct ProportionalBar: View {
    let fraction: Double
    let fill: Color
    var height: CGFloat = 4
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let clamped = max(0.03, min(1.0, fraction))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.08) : palette.surfaceChip)
                Capsule().fill(fill).frame(width: max(height, geo.size.width * clamped))
            }
        }
        .frame(height: height)
    }
}

extension View {
    func studioSurface(_ palette: GeminiPalette, cornerRadius: CGFloat = 10, elevated: Bool = true, strokeOpacity: Double = 0.75, lineWidth: CGFloat = 0.75) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background(elevated ? palette.surfaceElevated : palette.surface, in: shape)
            .overlay(shape.strokeBorder(palette.glassStroke.opacity(strokeOpacity), lineWidth: lineWidth))
    }
}

struct StudioKeyValueRow: View {
    let label: String
    let value: String
    var monospaced = false
    var valueColor: Color? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.system(size: 12.5)).foregroundStyle(palette.textSecondary)
            Spacer(minLength: 8)
            Text(value).font(.system(size: 12.5, weight: .medium, design: monospaced ? .monospaced : .default))
                .monospacedDigit().foregroundStyle(valueColor ?? palette.textPrimary).textSelection(.enabled)
        }
    }
}

struct StudioMetricTile: View {
    let label: String
    let value: String
    var caption: String? = nil
    var symbol: String? = nil
    var tone: StatusTone = .neutral
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: symbol == nil ? 4 : 6) {
            if let symbol {
                HStack(spacing: 6) {
                    Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.textSecondary).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(tone == .neutral ? palette.textTertiary : tone.color(in: palette))
                        .frame(width: 22, height: 22).background(palette.tintFill(for: tone), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            } else {
                Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.textTertiary).lineLimit(1)
            }
            Text(value).font(.system(size: symbol == nil ? 18 : 22, weight: .semibold)).monospacedDigit()
                .foregroundStyle((symbol != nil || tone == .neutral) ? palette.textPrimary : tone.color(in: palette)).lineLimit(1)
            if let caption, !caption.isEmpty {
                Text(caption).font(.system(size: symbol == nil ? 11 : 11.5))
                    .foregroundStyle(symbol == nil ? palette.textSecondary : palette.textTertiary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, symbol == nil ? 12 : 14).padding(.vertical, symbol == nil ? 10 : 14)
        .studioSurface(palette, cornerRadius: symbol == nil ? 10 : 12, elevated: symbol == nil)
    }
}

struct StudioCodeBox: View {
    let text: String
    var maxHeight: CGFloat = 180
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ScrollView {
            Text(text).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(palette.textPrimary)
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }
        .frame(maxHeight: maxHeight).studioSurface(palette, cornerRadius: 10)
    }
}

struct StudioFlatStatusRow: View {
    let title: String
    let detail: String
    let tone: StatusTone
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let (symbol, color): (String, Color) = switch tone {
        case .positive: ("checkmark.circle.fill", palette.positive)
        case .warning: ("exclamationmark.circle.fill", palette.warning)
        case .negative: ("xmark.circle.fill", palette.negative)
        case .accent: ("arrow.up.circle.fill", palette.blue)
        case .neutral: ("circle.dashed", palette.textTertiary)
        }
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(color).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(palette.textPrimary)
                Text(detail).font(.system(size: 12)).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }
}
