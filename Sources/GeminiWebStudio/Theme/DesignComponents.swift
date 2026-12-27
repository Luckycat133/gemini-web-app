import SwiftUI

/// Sleek 4-point Gemini sparkle matching Google's Gemini macOS app geometry.
struct GeminiSparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let cx = rect.midX
        let cy = rect.midY
        let r = s * 0.46
        let c1 = r * 0.34
        let c2 = r * 0.11

        var p = Path()
        p.move(to: CGPoint(x: cx, y: cy - r))
        p.addCurve(to: CGPoint(x: cx + r, y: cy), control1: CGPoint(x: cx + c2, y: cy - c1), control2: CGPoint(x: cx + c1, y: cy - c2))
        p.addCurve(to: CGPoint(x: cx, y: cy + r), control1: CGPoint(x: cx + c1, y: cy + c2), control2: CGPoint(x: cx + c2, y: cy + c1))
        p.addCurve(to: CGPoint(x: cx - r, y: cy), control1: CGPoint(x: cx - c2, y: cy + c1), control2: CGPoint(x: cx - c1, y: cy + c2))
        p.addCurve(to: CGPoint(x: cx, y: cy - r), control1: CGPoint(x: cx - c1, y: cy - c2), control2: CGPoint(x: cx - c2, y: cy - c1))
        p.closeSubpath()
        return p
    }
}

struct GeminiSparkleView: View {
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            GeminiSparkleShape()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.259, green: 0.522, blue: 0.957),
                            Color(red: 0.180, green: 0.455, blue: 0.960),
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomTrailing
                    )
                )
            RadialGradient(
                colors: [Color(red: 0.918, green: 0.263, blue: 0.208), .clear],
                center: UnitPoint(x: 0.50, y: 0.08),
                startRadius: 0,
                endRadius: size * 0.54
            )
            RadialGradient(
                colors: [Color(red: 0.984, green: 0.737, blue: 0.016), .clear],
                center: UnitPoint(x: 0.08, y: 0.50),
                startRadius: 0,
                endRadius: size * 0.50
            )
            RadialGradient(
                colors: [Color(red: 0.204, green: 0.659, blue: 0.325), .clear],
                center: UnitPoint(x: 0.50, y: 0.92),
                startRadius: 0,
                endRadius: size * 0.52
            )
        }
        .clipShape(GeminiSparkleShape())
        .frame(width: size, height: size)
    }
}

/// Compact inline status indicator (6pt dot + muted 12pt text, no bordered capsule).
struct InlineStatusDot: View {
    let text: String
    let tone: StatusTone
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let accent = tone.color(in: palette)
        HStack(spacing: 5) {
            Circle()
                .fill(accent)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(tone == .neutral ? palette.textTertiary : palette.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}

/// Soft glass tonal status pill with indicator dot.
struct StatusBadge: View {
    let text: String
    let tone: StatusTone
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let accent = tone.color(in: palette)
        HStack(spacing: 5.5) {
            Circle()
                .fill(accent)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(tone == .neutral ? palette.textSecondary : palette.textPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(palette.surfaceChip, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
        )
    }
}

/// Calm light-weight Gemini editorial page header.
struct GeminiPageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.colorScheme) private var colorScheme

    init(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer()
            trailing()
        }
    }
}

/// Signature translucent Liquid Glass floating Gemini hero capsule (modeled on Gemini.app's floating input pill).
struct GeminiHeroPill<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        content()
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(palette.surfaceHero)
                }
                .shadow(color: palette.pillShadowColor, radius: colorScheme == .dark ? 18 : 10, x: 0, y: colorScheme == .dark ? 6 : 2)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.6)
            )
    }
}

/// Compact architectural KPI tile with crisp tabular numerals and minimal chrome.
struct KPICard: View {
    let title: String
    let value: String
    let subtitle: String?
    let symbol: String
    let tone: StatusTone
    var progress: Double? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let accent = tone.color(in: palette)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(tone == .neutral ? palette.textTertiary : accent)
            }

            Text(value)
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Spacer(minLength: 4)

            if let progress {
                GeometryReader { geo in
                    let clamped = max(0.03, min(1.0, progress))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.surfaceChip)
                        Capsule()
                            .fill(accent)
                            .frame(width: geo.size.width * clamped)
                    }
                }
                .frame(height: 3)
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 106, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: colorScheme == .dark ? 12 : 4, x: 0, y: colorScheme == .dark ? 3 : 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
        )
    }
}

/// Calm architectural section container with subtle hairline border and zero nested-card clutter.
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
                    Text(title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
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
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: colorScheme == .dark ? 10 : 6, x: 0, y: colorScheme == .dark ? 3 : 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
        )
    }
}

/// Calm status row with tonal indicator dot inside a nested translucent surface.
struct GeminiStatusRow: View {
    let title: String
    let detail: String
    let tone: StatusTone
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let accent = tone.color(in: palette)
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(tone == .neutral ? palette.surfaceChip : accent.opacity(colorScheme == .dark ? 0.18 : 0.12))
                    .frame(width: 24, height: 24)
                Circle()
                    .fill(accent)
                    .frame(width: 8, height: 8)
            }
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Text(detail)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(palette.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.glassStroke.opacity(0.6), lineWidth: 0.5)
        )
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
                Capsule()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : palette.surfaceChip)
                Capsule()
                    .fill(fill)
                    .frame(width: max(height, geo.size.width * clamped))
            }
        }
        .frame(height: height)
    }
}

struct StudioSegmentedControl<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var badge: ((Option) -> Int?)? = nil
    var compact: Bool = false

    @Namespace private var thumbNamespace
    @State private var hoveredOption: Option?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let isDark = colorScheme == .dark
        let trackRadius: CGFloat = compact ? 8 : 10
        let thumbRadius: CGFloat = compact ? 6 : 7.5
        let trackFill = isDark
            ? Color.white.opacity(0.07)
            : Color(red: 0.906, green: 0.914, blue: 0.933)
        let thumbFill = isDark
            ? Color(red: 0.20, green: 0.22, blue: 0.26)
            : Color.white

        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option
                let isHovered = hoveredOption == option && !isSelected
                let count = badge?(option) ?? 0

                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(label(option))
                            .font(.system(size: compact ? 11.5 : 12.5, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.blue)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(palette.blue.opacity(0.14), in: Capsule())
                        }
                    }
                    .padding(.horizontal, compact ? 10 : 13)
                    .padding(.vertical, compact ? 4.5 : 5.5)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                .fill(thumbFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                        .strokeBorder(palette.glassStroke.opacity(0.8), lineWidth: 0.5)
                                )
                                .shadow(
                                    color: Color.black.opacity(isDark ? 0.30 : 0.08),
                                    radius: 2.5,
                                    x: 0,
                                    y: 1
                                )
                                .matchedGeometryEffect(id: "thumb", in: thumbNamespace)
                        } else if isHovered {
                            RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                .fill(isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.035))
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: thumbRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredOption = hovering ? option : (hoveredOption == option ? nil : hoveredOption)
                }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                .fill(trackFill)
                .overlay(
                    RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                        .strokeBorder(palette.glassStroke.opacity(0.75), lineWidth: 0.5)
                )
        )
    }
}

