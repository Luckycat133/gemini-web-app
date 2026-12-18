import SwiftUI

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
}

/// Color & surface tokens strictly implementing DESIGN.md (Google Gemini + Material 3 Expressive).
struct GeminiPalette {
    let scheme: ColorScheme

    private var dark: Bool { scheme == .dark }

    /// Main content backdrop: warm off-white (#FAF9F9) in Light, obsidian (#131314) in Dark.
    var canvas: Color {
        dark ? Color(red: 0.075, green: 0.075, blue: 0.078) : Color(red: 0.980, green: 0.976, blue: 0.976)
    }

    /// Fixed left navigation rail: pure white (#FFFFFF) in Light, #1B1C1E in Dark. Zero border.
    var sidebar: Color {
        dark ? Color(red: 0.106, green: 0.110, blue: 0.118) : Color.white
    }

    /// Primary card & floating pill surface: #FFFFFF in Light, #1E1F20 in Dark. Zero border.
    var surface: Color {
        dark ? Color(red: 0.118, green: 0.122, blue: 0.125) : Color.white
    }

    /// Secondary chip & active nav pill fill: #F2F0F0 in Light, #282A2C in Dark.
    var surfaceChip: Color {
        dark ? Color(red: 0.157, green: 0.165, blue: 0.173) : Color(red: 0.949, green: 0.941, blue: 0.941)
    }

    /// Subtle elevated nested surface inside cards.
    var surfaceElevated: Color {
        dark ? Color(red: 0.149, green: 0.157, blue: 0.165) : Color(red: 0.969, green: 0.965, blue: 0.965)
    }

    /// Hover fill for interactive pills and rows.
    var surfaceHover: Color {
        dark ? Color(red: 0.200, green: 0.212, blue: 0.224) : Color(red: 0.914, green: 0.906, blue: 0.906)
    }

    /// Active rail item fill: warm chip grey (#F2F0F0) in Light, #282A2C in Dark.
    var pillActive: Color {
        surfaceChip
    }

    /// Radial aurora glow peak (#C2E2FD in Light, deep Gemini sky mist in Dark).
    var glowPeak: Color {
        dark ? Color(red: 0.145, green: 0.302, blue: 0.545) : Color(red: 0.761, green: 0.886, blue: 0.992)
    }

    var glowSecondary: Color {
        dark ? Color(red: 0.275, green: 0.210, blue: 0.455) : Color(red: 0.855, green: 0.918, blue: 0.996)
    }

    /// Subtle divider used only sparingly inside dense sheets (never around cards or rail).
    var dividerSubtle: Color {
        dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06)
    }

    // Typography inks
    var textPrimary: Color {
        dark ? Color(red: 0.890, green: 0.890, blue: 0.890) : Color(red: 0.122, green: 0.122, blue: 0.122)
    }

    var textStrong: Color {
        dark ? Color.white : Color.black
    }

    var textSecondary: Color {
        dark ? Color(red: 0.604, green: 0.627, blue: 0.651) : Color(red: 0.267, green: 0.278, blue: 0.275)
    }

    var textTertiary: Color {
        dark ? Color(red: 0.455, green: 0.478, blue: 0.502) : Color(red: 0.451, green: 0.451, blue: 0.451)
    }

    // Strict Gemini primary & semantic tones
    /// Primary pill fill: Pale Sky Blue (#9DD2FF Light / #A8C7FA Dark) paired with dark ink.
    var primaryFill: Color {
        dark ? Color(red: 0.659, green: 0.780, blue: 0.980) : Color(red: 0.616, green: 0.824, blue: 1.0)
    }

    var onPrimary: Color {
        dark ? Color(red: 0.016, green: 0.118, blue: 0.286) : Color.black
    }

    /// Google Blue (#0B57D0 Light / #8AB4F8 Dark) for text links & subtle accents.
    var blue: Color {
        dark ? Color(red: 0.541, green: 0.706, blue: 0.973) : Color(red: 0.043, green: 0.341, blue: 0.816)
    }

    var positive: Color {
        dark ? Color(red: 0.506, green: 0.788, blue: 0.584) : Color(red: 0.075, green: 0.451, blue: 0.200)
    }

    var warning: Color {
        dark ? Color(red: 0.992, green: 0.839, blue: 0.388) : Color(red: 0.690, green: 0.376, blue: 0.0)
    }

    var negative: Color {
        dark ? Color(red: 0.949, green: 0.545, blue: 0.510) : Color(red: 0.702, green: 0.149, blue: 0.118)
    }

    var purple: Color {
        dark ? Color(red: 0.773, green: 0.541, blue: 0.976) : Color(red: 0.482, green: 0.122, blue: 0.635)
    }

    /// Level 1 card shadow (whisper soft in Light, zero halo in Dark).
    var cardShadowColor: Color {
        dark ? Color.black.opacity(0.24) : Color.black.opacity(0.042)
    }

    /// Level 2 floating hero pill shadow.
    var pillShadowColor: Color {
        dark ? Color.black.opacity(0.38) : Color.black.opacity(0.085)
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

/// Soft radial sky-blue aurora glow behind the main hero (confined strictly to main canvas).
struct GeminiAuroraBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ZStack {
            RadialGradient(
                colors: [
                    palette.glowPeak.opacity(colorScheme == .dark ? 0.34 : 0.62),
                    palette.glowSecondary.opacity(colorScheme == .dark ? 0.14 : 0.26),
                    Color.clear,
                ],
                center: UnitPoint(x: 0.50, y: 0.16),
                startRadius: 10,
                endRadius: 420
            )
            .scaleEffect(x: 1.45, y: 0.85, anchor: .top)
            .allowsHitTesting(false)
        }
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

/// Borderless Material 3 Expressive pill button implementing DESIGN.md strictly.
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
                return (configuration.isPressed ? palette.surfaceHover : palette.surfaceChip)
            case .ghost:
                return configuration.isPressed ? palette.surfaceChip : Color.clear
            case .destructive:
                return palette.negative.opacity(configuration.isPressed ? 0.22 : 0.12)
            }
        }()
        let fg: Color = {
            switch kind {
            case .primary: return palette.onPrimary
            case .tonal: return palette.textStrong
            case .ghost: return palette.blue
            case .destructive: return palette.negative
            }
        }()

        configuration.label
            .font(.system(size: compact ? 12.5 : 13.5, weight: .medium))
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 6 : 9)
            .background(bg, in: Capsule())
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
                (configuration.isPressed ? palette.surfaceHover : palette.surfaceChip),
                in: Circle()
            )
            .opacity(isEnabled ? 1.0 : 0.42)
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: configuration.isPressed)
    }
}

/// Borderless soft tonal status pill with 6.5px indicator dot.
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
        .padding(.vertical, 5)
        .background(
            tone == .neutral
                ? palette.surfaceChip
                : accent.opacity(colorScheme == .dark ? 0.14 : 0.10),
            in: Capsule()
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

/// Signature 32px floating Gemini hero pill (zero border, level-2 elevation shadow).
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
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .fill(palette.surface)
                    .shadow(color: palette.pillShadowColor, radius: 18, x: 0, y: 6)
            )
    }
}

/// Borderless 28px Bento metric card with calm light-weight tabular numeral.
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
                        .fill(tone == .neutral ? palette.surfaceChip : accent.opacity(colorScheme == .dark ? 0.15 : 0.10))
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
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: 14, x: 0, y: 3)
        )
    }
}

/// Borderless 28px tonal section card implementing DESIGN.md elevation & whitespace rules.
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
        VStack(alignment: .leading, spacing: 18) {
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
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: 16, x: 0, y: 4)
        )
    }
}

/// Calm status row using a soft tonal indicator dot instead of harsh warning triangles.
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
                    .fill(tone == .neutral ? palette.surfaceChip : accent.opacity(colorScheme == .dark ? 0.16 : 0.12))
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
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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

    static func relativeTime(_ date: Date?, relativeTo now: Date = Date()) -> String {
        guard let date else { return "Never" }
        let delta = Int(now.timeIntervalSince(date))
        if delta < 5 { return "Just now" }
        if delta < 60 { return "\(delta)s ago" }
        if delta < 3600 { return "\(delta / 60)m ago" }
        return "\(delta / 3600)h ago"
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
