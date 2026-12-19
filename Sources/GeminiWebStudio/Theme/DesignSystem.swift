import GeminiWebCoreKit
import SwiftUI

private struct StudioLanguageKey: EnvironmentKey {
    static let defaultValue: ResolvedStudioLanguage = AppLanguageMode.system.resolved()
}

extension EnvironmentValues {
    var studioLang: ResolvedStudioLanguage {
        get { self[StudioLanguageKey.self] }
        set { self[StudioLanguageKey.self] = newValue }
    }
}

enum GeminiAppearanceMode: String, CaseIterable, Identifiable {
    case system = "Auto"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    func label(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .system: return lang.text(zh: "自动", en: "Auto")
        case .light: return lang.text(zh: "浅色", en: "Light")
        case .dark: return lang.text(zh: "深色", en: "Dark")
        }
    }
}

extension AppLanguageMode {
    func shortLabel(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .system: return lang.text(zh: "自动", en: "Auto")
        case .zhHans: return "中文"
        case .en: return "EN"
        }
    }
}

extension AppUpdateStatus {
    /// Semver comparison between `latestVersion` and `currentVersion` (`>0` upgrade, `0` same, `<0` newer local build).
    var semverComparison: Int? {
        guard let latest = latestVersion, !latest.isEmpty else { return nil }
        return UpdateService.compareSemver(latest, currentVersion)
    }

    /// Single source of truth across sidebar badges and SettingsView to prevent badge drift or downgrade prompts.
    var hasEffectiveUpdate: Bool {
        if let cmp = semverComparison {
            return cmp > 0
        }
        return updateAvailable
    }

    var isExactSameRelease: Bool {
        !hasEffectiveUpdate && semverComparison == 0
    }

    var isNewerThanPublishedRelease: Bool {
        !hasEffectiveUpdate && (semverComparison.map { $0 < 0 } ?? false)
    }
}

/// First-party color & surface tokens reverse-engineered from `/Applications/Gemini.app`
/// (`Assets.car` GM3v13 Light & Dark palettes + live macOS window atmosphere).
struct GeminiPalette {
    let scheme: ColorScheme

    private var dark: Bool { scheme == .dark }

    /// Main content canvas: exact `/Applications/Gemini.app` `#FFFFFF` (Light) and `#131314` (Dark).
    var canvas: Color {
        dark ? Color(red: 0.0745, green: 0.0745, blue: 0.0784) : Color.white
    }

    /// Left navigation rail: soft neutral `#F5F5F7` (Light), GM3v13 `#1E1F20` (Dark).
    var sidebar: Color {
        dark ? Color(red: 0.118, green: 0.122, blue: 0.125) : Color(red: 0.961, green: 0.961, blue: 0.969)
    }

    /// Primary surface container: calm `#F8F8FA` (Light), translucent `#1E1F20@0.90` (Dark).
    var surface: Color {
        dark ? Color(red: 0.118, green: 0.122, blue: 0.125).opacity(0.90) : Color(red: 0.973, green: 0.973, blue: 0.980)
    }

    /// Hero floating Liquid Glass pill surface matching Gemini.app's prompt capsule.
    var surfaceHero: Color {
        dark ? Color(red: 0.145, green: 0.153, blue: 0.165).opacity(0.72) : Color.white.opacity(0.76)
    }

    /// Subtle translucent hairline rim around glass cards & floating pills.
    var glassStroke: Color {
        dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07)
    }

    /// Secondary chip & control pill fill: neutral `#ECECEF` (Light), translucent glass `white@0.08` (Dark).
    var surfaceChip: Color {
        dark ? Color.white.opacity(0.08) : Color(red: 0.925, green: 0.925, blue: 0.937)
    }

    /// Nested row surface inside cards: `#FFFFFF` (Light), smoky glass `#222634@0.55` (Dark).
    var surfaceElevated: Color {
        dark ? Color(red: 0.133, green: 0.149, blue: 0.204).opacity(0.55) : Color.white
    }

    /// Hover fill for interactive pills and rows.
    var surfaceHover: Color {
        dark ? Color.white.opacity(0.14) : Color(red: 0.890, green: 0.890, blue: 0.906)
    }

    /// Active rail item capsule fill: exact Gemini.app `#E5E5EA` (Light), `white@0.11` (Dark).
    var pillActive: Color {
        dark ? Color.white.opacity(0.11) : Color(red: 0.898, green: 0.898, blue: 0.918)
    }

    var pillActiveText: Color {
        dark ? Color(red: 0.890, green: 0.890, blue: 0.890) : Color(red: 0.122, green: 0.122, blue: 0.122)
    }

    /// Deep midnight-indigo ambient glow matching real `/Applications/Gemini.app` dark canvas.
    var glowPeak: Color {
        dark ? Color(red: 0.114, green: 0.200, blue: 0.447) : Color.clear
    }

    var glowSecondary: Color {
        dark ? Color(red: 0.075, green: 0.133, blue: 0.310) : Color.clear
    }

    var dividerSubtle: Color {
        dark ? Color.white.opacity(0.07) : Color.black.opacity(0.065)
    }

    // Monochrome-first typography inks
    var textPrimary: Color {
        dark ? Color(red: 0.910, green: 0.914, blue: 0.925) : Color(red: 0.110, green: 0.110, blue: 0.118)
    }

    var textStrong: Color {
        dark ? Color.white : Color(red: 0.078, green: 0.078, blue: 0.086)
    }

    var textSecondary: Color {
        dark ? Color(red: 0.690, green: 0.706, blue: 0.737) : Color(red: 0.341, green: 0.341, blue: 0.361)
    }

    var textTertiary: Color {
        dark ? Color(red: 0.490, green: 0.506, blue: 0.541) : Color(red: 0.510, green: 0.510, blue: 0.529)
    }

    // Near-black ink primary fill in Light Mode; crisp slate-white in Dark Mode
    var primaryFill: Color {
        dark ? Color(red: 0.910, green: 0.925, blue: 0.961) : Color(red: 0.110, green: 0.110, blue: 0.118)
    }

    var onPrimary: Color {
        dark ? Color(red: 0.059, green: 0.082, blue: 0.118) : Color.white
    }

    var blue: Color {
        dark ? Color(red: 0.569, green: 0.737, blue: 0.980) : Color(red: 0.165, green: 0.380, blue: 0.765)
    }

    var positive: Color {
        dark ? Color(red: 0.337, green: 0.788, blue: 0.502) : Color(red: 0.086, green: 0.486, blue: 0.220)
    }

    var warning: Color {
        dark ? Color(red: 0.965, green: 0.769, blue: 0.290) : Color(red: 0.663, green: 0.384, blue: 0.020)
    }

    var negative: Color {
        dark ? Color(red: 0.937, green: 0.443, blue: 0.427) : Color(red: 0.722, green: 0.165, blue: 0.137)
    }

    var purple: Color {
        dark ? Color(red: 0.718, green: 0.580, blue: 0.965) : Color(red: 0.431, green: 0.227, blue: 0.678)
    }

    var cardShadowColor: Color {
        dark ? Color.black.opacity(0.28) : Color.black.opacity(0.025)
    }

    var pillShadowColor: Color {
        dark ? Color.black.opacity(0.38) : Color.black.opacity(0.035)
    }
}

enum StatusTone {
    case positive
    case warning
    case negative
    case accent
    case neutral

    func color(in palette: GeminiPalette) -> Color {
        switch self {
        case .positive: return palette.positive
        case .warning: return palette.warning
        case .negative: return palette.negative
        case .accent: return palette.blue
        case .neutral: return palette.textTertiary
        }
    }
}

/// Atmospheric deep midnight-indigo radial aura matching native `/Applications/Gemini.app` (Dark Mode only).
struct GeminiAuroraBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        Group {
            if colorScheme == .dark {
                ZStack {
                    RadialGradient(
                        colors: [
                            palette.glowPeak.opacity(0.58),
                            palette.glowSecondary.opacity(0.28),
                            Color.clear,
                        ],
                        center: UnitPoint(x: 0.54, y: 0.72),
                        startRadius: 20,
                        endRadius: 560
                    )
                    .scaleEffect(x: 1.55, y: 1.05, anchor: .center)

                    RadialGradient(
                        colors: [
                            palette.glowPeak.opacity(0.22),
                            Color.clear,
                        ],
                        center: UnitPoint(x: 0.82, y: 0.12),
                        startRadius: 10,
                        endRadius: 360
                    )
                }
            } else {
                Color.clear
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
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

enum GeminiPillKind {
    case primary
    case tonal
    case ghost
    case destructive
}

/// Material 3 Expressive translucent capsule button matching native Gemini.app.
struct GeminiPillButtonStyle: ButtonStyle {
    let kind: GeminiPillKind
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, kind: kind, compact: compact)
    }

    private struct PillButtonBody: View {
        let configuration: Configuration
        let kind: GeminiPillKind
        let compact: Bool
        @State private var isHovered: Bool = false
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let palette = GeminiPalette(scheme: colorScheme)
            let bg: Color = {
                switch kind {
                case .primary:
                    return palette.primaryFill.opacity(configuration.isPressed ? 0.80 : (isHovered ? 0.90 : 1.0))
                case .tonal:
                    return (configuration.isPressed || isHovered) ? palette.surfaceHover : palette.surfaceChip
                case .ghost:
                    return (configuration.isPressed || isHovered) ? palette.surfaceChip : Color.clear
                case .destructive:
                    return palette.negative.opacity(configuration.isPressed ? 0.26 : (isHovered ? 0.20 : 0.14))
                }
            }()
            let fg: Color = {
                switch kind {
                case .primary: return palette.onPrimary
                case .tonal: return palette.textPrimary
                case .ghost: return palette.blue
                case .destructive: return palette.negative
                }
            }()

            configuration.label
                .font(.system(size: compact ? 12.5 : 13.5, weight: .medium))
                .foregroundStyle(fg)
                .padding(.horizontal, compact ? 13 : 17)
                .padding(.vertical, compact ? 6.5 : 9)
                .background(bg, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            kind == .tonal ? palette.glassStroke : Color.clear,
                            lineWidth: 0.5
                        )
                )
                .opacity(isEnabled ? 1.0 : 0.42)
                .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.82), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.14), value: isHovered)
                .onHover { hovering in isHovered = hovering }
        }
    }
}

extension ButtonStyle where Self == GeminiPillButtonStyle {
    static var geminiPrimary: GeminiPillButtonStyle { GeminiPillButtonStyle(kind: .primary) }
    static var geminiTonal: GeminiPillButtonStyle { GeminiPillButtonStyle(kind: .tonal) }
    static var geminiGhost: GeminiPillButtonStyle { GeminiPillButtonStyle(kind: .ghost) }
    static var geminiDestructive: GeminiPillButtonStyle { GeminiPillButtonStyle(kind: .destructive) }
    static var geminiPrimaryCompact: GeminiPillButtonStyle { GeminiPillButtonStyle(kind: .primary, compact: true) }
    static var geminiTonalCompact: GeminiPillButtonStyle { GeminiPillButtonStyle(kind: .tonal, compact: true) }
}

struct GeminiIconCircleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        IconCircleBody(configuration: configuration)
    }

    private struct IconCircleBody: View {
        let configuration: Configuration
        @State private var isHovered: Bool = false
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let palette = GeminiPalette(scheme: colorScheme)
            configuration.label
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(isHovered ? palette.textPrimary : palette.textSecondary)
                .frame(width: 34, height: 34)
                .background(
                    (configuration.isPressed || isHovered) ? palette.surfaceHover : palette.surfaceChip,
                    in: Circle()
                )
                .overlay(Circle().strokeBorder(palette.glassStroke, lineWidth: 0.5))
                .opacity(isEnabled ? 1.0 : 0.42)
                .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.82), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.14), value: isHovered)
                .onHover { hovering in isHovered = hovering }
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
                    .font(.system(size: 28, weight: .light))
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

typealias MetricCard = KPICard

/// Calm architectural section container with subtle hairline border and zero nested-card clutter.
struct SectionCard<HeaderTrailing: View, Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder let trailing: () -> HeaderTrailing
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    init(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: @escaping () -> HeaderTrailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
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
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: colorScheme == .dark ? 14 : 4, x: 0, y: colorScheme == .dark ? 4 : 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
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

enum Formatters {
    static func duration(ms: Int) -> String {
        if ms < 1000 {
            return "\(ms)ms"
        }
        let seconds = Double(ms) / 1000.0
        if seconds < 60 {
            return String(format: "%.1fs", seconds)
        }
        let mins = Int(seconds) / 60
        let rem = Int(seconds) % 60
        return "\(mins)m \(rem)s"
    }

    static func tokens(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.2fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1fK", Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    static func bytes(_ count: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: count)
    }

    static func uptime(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return "\(h)h \(m)m"
        }
        if m > 0 {
            return "\(m)m \(s)s"
        }
        return "\(s)s"
    }

    private static let clockStyle = Date.VerbatimFormatStyle(
        format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
        timeZone: .autoupdatingCurrent,
        calendar: .autoupdatingCurrent
    )

    static func relativeTime(
        _ date: Date?,
        relativeTo now: Date = Date(),
        lang: ResolvedStudioLanguage = .en
    ) -> String {
        guard let date else { return lang.text(zh: "从未", en: "Never") }
        let delta = Int(now.timeIntervalSince(date))
        if delta < 5 { return lang.text(zh: "刚刚", en: "Just now") }
        if delta < 60 { return lang.text(zh: "\(delta) 秒前", en: "\(delta)s ago") }
        if delta < 3600 { return lang.text(zh: "\(delta / 60) 分钟前", en: "\(delta / 60)m ago") }
        return lang.text(zh: "\(delta / 3600) 小时前", en: "\(delta / 3600)h ago")
    }

    static func clockTime(_ epoch: Double) -> String {
        Date(timeIntervalSince1970: epoch).formatted(clockStyle)
    }

    static func percent(_ ratio: Double) -> String {
        String(format: "%.0f%%", max(0, min(1, ratio)) * 100.0)
    }

    static func shortReset(_ raw: String) -> String {
        if let regex = try? NSRegularExpression(pattern: #"(?:^|[T\s])(\d{2}:\d{2})(?::\d{2})?"#),
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range(at: 1), in: raw) {
            return String(raw[range])
        }
        return raw
    }
}
