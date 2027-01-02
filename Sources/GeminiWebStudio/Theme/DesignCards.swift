import SwiftUI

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
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: colorScheme == .dark ? 10 : 6, x: 0, y: colorScheme == .dark ? 3 : 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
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
