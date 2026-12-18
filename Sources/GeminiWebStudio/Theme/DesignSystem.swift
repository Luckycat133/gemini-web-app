import SwiftUI

struct GeminiPalette {
    let scheme: ColorScheme

    private var dark: Bool { scheme == .dark }

    var canvas: Color {
        dark ? Color(red: 0.075, green: 0.075, blue: 0.078) : Color.white
    }

    var sidebar: Color {
        dark ? Color(red: 0.106, green: 0.110, blue: 0.118) : Color(red: 0.941, green: 0.957, blue: 0.976)
    }

    var surface: Color {
        dark ? Color(red: 0.118, green: 0.122, blue: 0.125) : Color(red: 0.973, green: 0.980, blue: 0.992)
    }

    var surfaceElevated: Color {
        dark ? Color(red: 0.145, green: 0.149, blue: 0.157) : Color(red: 0.937, green: 0.953, blue: 0.973)
    }

    var surfaceHover: Color {
        dark ? Color(red: 0.157, green: 0.165, blue: 0.173) : Color(red: 0.898, green: 0.925, blue: 0.961)
    }

    var pillActive: Color {
        dark ? Color(red: 0.180, green: 0.188, blue: 0.200) : Color(red: 0.827, green: 0.890, blue: 0.992)
    }

    var border: Color {
        dark ? Color.white.opacity(0.075) : Color.black.opacity(0.075)
    }

    var borderSubtle: Color {
        dark ? Color.white.opacity(0.045) : Color.black.opacity(0.045)
    }

    var textPrimary: Color {
        dark ? Color(red: 0.890, green: 0.890, blue: 0.890) : Color(red: 0.122, green: 0.122, blue: 0.122)
    }

    var textSecondary: Color {
        dark ? Color(red: 0.604, green: 0.627, blue: 0.651) : Color(red: 0.373, green: 0.388, blue: 0.408)
    }

    var textTertiary: Color {
        dark ? Color(red: 0.470, green: 0.490, blue: 0.510) : Color(red: 0.490, green: 0.510, blue: 0.540)
    }

    // Google Material 3 / Gemini brand tones
    var blue: Color {
        dark ? Color(red: 0.659, green: 0.780, blue: 0.980) : Color(red: 0.043, green: 0.341, blue: 0.816)
    }

    var onBlue: Color {
        dark ? Color(red: 0.024, green: 0.180, blue: 0.435) : Color.white
    }

    var positive: Color {
        dark ? Color(red: 0.506, green: 0.788, blue: 0.584) : Color(red: 0.078, green: 0.424, blue: 0.180)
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

    var geminiGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.259, green: 0.522, blue: 0.957),
                Color(red: 0.608, green: 0.447, blue: 0.796),
                Color(red: 0.851, green: 0.396, blue: 0.439),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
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
        case .neutral: return palette.textSecondary
        }
    }

    var color: Color {
        switch self {
        case .positive: return Color(red: 0.506, green: 0.788, blue: 0.584)
        case .warning: return Color(red: 0.992, green: 0.839, blue: 0.388)
        case .negative: return Color(red: 0.949, green: 0.545, blue: 0.510)
        case .accent: return Color(red: 0.659, green: 0.780, blue: 0.980)
        case .neutral: return .secondary
        }
    }
}

/// Sleek 4-point Gemini sparkle matching Google's Gemini app geometry.
struct GeminiSparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let cx = rect.midX
        let cy = rect.midY
        let r = s * 0.46
        let c1 = r * 0.24
        let c2 = r * 0.025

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
            // Base Google Blue fill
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
            // Top lobe: Google Red
            RadialGradient(
                colors: [Color(red: 0.918, green: 0.263, blue: 0.208), .clear],
                center: UnitPoint(x: 0.50, y: 0.08),
                startRadius: 0,
                endRadius: size * 0.54
            )
            // Left lobe: Google Yellow
            RadialGradient(
                colors: [Color(red: 0.984, green: 0.737, blue: 0.016), .clear],
                center: UnitPoint(x: 0.08, y: 0.50),
                startRadius: 0,
                endRadius: size * 0.50
            )
            // Bottom lobe: Google Green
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
                return palette.blue.opacity(configuration.isPressed ? 0.82 : 1.0)
            case .tonal:
                return palette.surfaceHover.opacity(configuration.isPressed ? 0.75 : 1.0)
            case .ghost:
                return configuration.isPressed ? palette.surfaceHover : Color.clear
            case .destructive:
                return palette.negative.opacity(configuration.isPressed ? 0.24 : 0.14)
            }
        }()
        let fg: Color = {
            switch kind {
            case .primary: return palette.onBlue
            case .tonal, .ghost: return palette.textPrimary
            case .destructive: return palette.negative
            }
        }()
        let stroke: Color = {
            switch kind {
            case .primary: return Color.clear
            case .tonal: return palette.border
            case .ghost: return Color.clear
            case .destructive: return palette.negative.opacity(0.25)
            }
        }()

        configuration.label
            .font(compact ? .caption.weight(.medium) : .callout.weight(.medium))
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? 11 : 16)
            .padding(.vertical, compact ? 5 : 8)
            .background(bg, in: Capsule())
            .overlay(Capsule().strokeBorder(stroke, lineWidth: 1))
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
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
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(palette.textPrimary)
            .frame(width: 32, height: 32)
            .background(
                (configuration.isPressed ? palette.pillActive : palette.surfaceHover),
                in: Circle()
            )
            .overlay(Circle().strokeBorder(palette.border, lineWidth: 1))
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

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
                .font(.caption.weight(.medium))
                .foregroundStyle(tone == .neutral ? palette.textSecondary : accent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(accent.opacity(colorScheme == .dark ? 0.13 : 0.10), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(accent.opacity(colorScheme == .dark ? 0.22 : 0.16), lineWidth: 0.75)
        )
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let subtitle: String?
    let symbol: String
    let tone: StatusTone
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let accent = tone.color(in: palette)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                ZStack {
                    Circle()
                        .fill(accent.opacity(0.13))
                        .frame(width: 28, height: 28)
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                }
            }
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }
}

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
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer()
                trailing()
            }
            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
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
        // Condense ISO or "YYYY-MM-DD HH:MM:SS CST" into "HH:MM" for compact cards
        if let regex = try? NSRegularExpression(pattern: #"(?:^|[T\s])(\d{2}:\d{2})(?::\d{2})?"#),
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range(at: 1), in: raw) {
            return String(raw[range])
        }
        return raw
    }
}
