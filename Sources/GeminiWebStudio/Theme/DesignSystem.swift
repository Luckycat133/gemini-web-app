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

/// First-party color & surface tokens reverse-engineered from `/Applications/Gemini.app`
/// (`Assets.car` GM3v13 Light & Dark palettes + live macOS window atmosphere).
struct GeminiPalette {
    let scheme: ColorScheme

    private var dark: Bool { scheme == .dark }

    /// Main content canvas: GM3v13 Surface `#FFFFFF` (Light), deep midnight `#0C0D12` (Dark).
    var canvas: Color {
        dark ? Color(red: 0.047, green: 0.051, blue: 0.071) : Color.white
    }

    /// Left navigation rail: GM3v13 SurfaceContainer `#F0F4F9` (Light), matte obsidian `#191A1D` (Dark).
    var sidebar: Color {
        dark ? Color(red: 0.098, green: 0.102, blue: 0.114) : Color(red: 0.941, green: 0.957, blue: 0.976)
    }

    /// Primary glass card surface: luminous translucent `#FFFFFF@0.94` (Light), smoky slate-blue glass `#202533@0.72` (Dark).
    var surface: Color {
        dark ? Color(red: 0.125, green: 0.145, blue: 0.200).opacity(0.72) : Color.white.opacity(0.94)
    }

    /// Hero floating pill surface matching Gemini.app's prompt capsule.
    var surfaceHero: Color {
        dark ? Color(red: 0.149, green: 0.173, blue: 0.239).opacity(0.78) : Color.white.opacity(0.97)
    }

    /// Subtle translucent hairline rim around glass cards & floating pills.
    var glassStroke: Color {
        dark ? Color.white.opacity(0.11) : Color(red: 0.769, green: 0.780, blue: 0.773).opacity(0.55)
    }

    /// Secondary chip & control pill fill: GM3v13 SurfaceContainerHigh `#E9EEF6` (Light), translucent glass `#FFFFFF@0.09` (Dark).
    var surfaceChip: Color {
        dark ? Color.white.opacity(0.09) : Color(red: 0.914, green: 0.933, blue: 0.965)
    }

    /// Nested row surface inside cards: GM3v13 SurfaceContainerLow `#F8FAFD` (Light), smoky glass `#282E3E@0.56` (Dark).
    var surfaceElevated: Color {
        dark ? Color(red: 0.157, green: 0.180, blue: 0.243).opacity(0.56) : Color(red: 0.973, green: 0.980, blue: 0.992)
    }

    /// Hover fill for interactive pills and rows.
    var surfaceHover: Color {
        dark ? Color.white.opacity(0.15) : Color(red: 0.867, green: 0.890, blue: 0.918)
    }

    /// Active rail item capsule fill: GM3v13 PrimaryContainer `#D3E3FD` (Light), Gemini.app capsule `white@0.12` (Dark).
    var pillActive: Color {
        dark ? Color.white.opacity(0.12) : Color(red: 0.827, green: 0.890, blue: 0.992)
    }

    var pillActiveText: Color {
        dark ? Color.white : Color(red: 0.031, green: 0.259, blue: 0.627)
    }

    /// Deep midnight-indigo ambient glow matching real `/Applications/Gemini.app` dark canvas.
    var glowPeak: Color {
        dark ? Color(red: 0.114, green: 0.200, blue: 0.447) : Color(red: 0.827, green: 0.890, blue: 0.992)
    }

    var glowSecondary: Color {
        dark ? Color(red: 0.075, green: 0.133, blue: 0.310) : Color(red: 0.945, green: 0.902, blue: 0.996)
    }

    var dividerSubtle: Color {
        dark ? Color.white.opacity(0.08) : Color(red: 0.769, green: 0.780, blue: 0.773).opacity(0.45)
    }

    // Exact GM3v13 Typography inks from Gemini.app Assets.car
    var textPrimary: Color {
        dark ? Color(red: 0.890, green: 0.890, blue: 0.890) : Color(red: 0.122, green: 0.122, blue: 0.122)
    }

    var textStrong: Color {
        dark ? Color.white : Color(red: 0.08, green: 0.08, blue: 0.09)
    }

    var textSecondary: Color {
        dark ? Color(red: 0.769, green: 0.780, blue: 0.773) : Color(red: 0.267, green: 0.278, blue: 0.275)
    }

    var textTertiary: Color {
        dark ? Color(red: 0.557, green: 0.569, blue: 0.561) : Color(red: 0.455, green: 0.467, blue: 0.459)
    }

    // Exact GM3v13 Primary & Semantic colors from Gemini.app Assets.car
    var primaryFill: Color {
        dark ? Color(red: 0.659, green: 0.780, blue: 0.980) : Color(red: 0.043, green: 0.341, blue: 0.816)
    }

    var onPrimary: Color {
        dark ? Color(red: 0.024, green: 0.180, blue: 0.435) : Color.white
    }

    var blue: Color {
        dark ? Color(red: 0.659, green: 0.780, blue: 0.980) : Color(red: 0.043, green: 0.341, blue: 0.816)
    }

    var positive: Color {
        dark ? Color(red: 0.427, green: 0.835, blue: 0.549) : Color(red: 0.078, green: 0.424, blue: 0.180)
    }

    var warning: Color {
        dark ? Color(red: 0.992, green: 0.839, blue: 0.388) : Color(red: 0.690, green: 0.376, blue: 0.0)
    }

    var negative: Color {
        dark ? Color(red: 0.949, green: 0.722, blue: 0.710) : Color(red: 0.702, green: 0.149, blue: 0.118)
    }

    var purple: Color {
        dark ? Color(red: 0.792, green: 0.620, blue: 0.988) : Color(red: 0.482, green: 0.122, blue: 0.635)
    }

    var cardShadowColor: Color {
        dark ? Color.black.opacity(0.32) : Color(red: 0.043, green: 0.141, blue: 0.341).opacity(0.055)
    }

    var pillShadowColor: Color {
        dark ? Color.black.opacity(0.45) : Color(red: 0.043, green: 0.141, blue: 0.341).opacity(0.09)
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

/// Atmospheric deep midnight-indigo radial aura matching native `/Applications/Gemini.app`.
struct GeminiAuroraBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ZStack {
            // Lower-center luminous navy/indigo bloom (signature native Gemini.app atmosphere)
            RadialGradient(
                colors: [
                    palette.glowPeak.opacity(colorScheme == .dark ? 0.62 : 0.48),
                    palette.glowSecondary.opacity(colorScheme == .dark ? 0.32 : 0.22),
                    Color.clear,
                ],
                center: UnitPoint(x: 0.54, y: 0.72),
                startRadius: 20,
                endRadius: 560
            )
            .scaleEffect(x: 1.55, y: 1.05, anchor: .center)

            // Subtle upper-right celestial mist
            RadialGradient(
                colors: [
                    palette.glowPeak.opacity(colorScheme == .dark ? 0.24 : 0.36),
                    Color.clear,
                ],
                center: UnitPoint(x: 0.82, y: 0.12),
                startRadius: 10,
                endRadius: 360
            )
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let bg: Color = {
            switch kind {
            case .primary:
                return palette.primaryFill.opacity(configuration.isPressed ? 0.82 : 1.0)
            case .tonal:
                return configuration.isPressed ? palette.surfaceHover : palette.surfaceChip
            case .ghost:
                return configuration.isPressed ? palette.surfaceChip : Color.clear
            case .destructive:
                return palette.negative.opacity(configuration.isPressed ? 0.24 : 0.14)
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
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: configuration.isPressed)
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let palette = GeminiPalette(scheme: colorScheme)
        configuration.label
            .font(.system(size: 13.5, weight: .medium))
            .foregroundStyle(palette.textSecondary)
            .frame(width: 34, height: 34)
            .background(
                configuration.isPressed ? palette.surfaceHover : palette.surfaceChip,
                in: Circle()
            )
            .overlay(Circle().strokeBorder(palette.glassStroke, lineWidth: 0.5))
            .opacity(isEnabled ? 1.0 : 0.42)
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: configuration.isPressed)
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
        HStack(spacing: 6) {
            Circle()
                .fill(accent)
                .frame(width: 6.5, height: 6.5)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tone == .neutral ? palette.textSecondary : accent)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5.5)
        .background(
            tone == .neutral
                ? palette.surfaceChip
                : accent.opacity(colorScheme == .dark ? 0.16 : 0.11),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    tone == .neutral ? palette.glassStroke : accent.opacity(colorScheme == .dark ? 0.25 : 0.18),
                    lineWidth: 0.5
                )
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

/// Signature 28px translucent floating Gemini hero capsule (modeled on Gemini.app's main input pill).
struct GeminiHeroPill<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        content()
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(palette.surfaceHero)
                    .shadow(color: palette.pillShadowColor, radius: 22, x: 0, y: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.75)
            )
    }
}

/// Glass Bento metric card with tabular numerals and soft luminous rim.
struct MetricCard: View {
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                ZStack {
                    Circle()
                        .fill(tone == .neutral ? palette.surfaceChip : accent.opacity(colorScheme == .dark ? 0.16 : 0.11))
                        .frame(width: 30, height: 30)
                    Image(systemName: symbol)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(tone == .neutral ? palette.textSecondary : accent)
                }
            }

            Text(value)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(palette.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.70)

            if let progress {
                GeometryReader { geo in
                    let clamped = max(0.04, min(1.0, progress))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.surfaceChip)
                        Capsule()
                            .fill(accent)
                            .frame(width: geo.size.width * clamped)
                    }
                }
                .frame(height: 5)
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: 16, x: 0, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.6)
        )
    }
}

/// Translucent 24px Gemini glass section card.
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
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                trailing()
            }
            content()
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: 18, x: 0, y: 5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.6)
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
