import AppKit
import SwiftUI

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .followsWindowActiveState

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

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

/// Compact tinted status pill with indicator dot.
struct StatusBadge: View {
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
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tone == .neutral ? palette.textSecondary : palette.textPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 8.5)
        .padding(.vertical, 3.5)
        .background(palette.tintFill(for: tone), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(accent.opacity(tone == .neutral ? 0.14 : 0.25), lineWidth: 0.5)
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
