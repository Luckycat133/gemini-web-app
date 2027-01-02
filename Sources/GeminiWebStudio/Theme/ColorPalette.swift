import GeminiWebCoreKit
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

    func label(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .system: return lang.text(zh: "自动", en: "Auto")
        case .light: return lang.text(zh: "浅色", en: "Light")
        case .dark: return lang.text(zh: "深色", en: "Dark")
        }
    }
}

/// First-party color & surface tokens reverse-engineered from `/Applications/Gemini.app`
/// (`Assets.car` GM3v13 Light & Dark palettes + live macOS window atmosphere).
struct GeminiPalette {
    let scheme: ColorScheme

    private var dark: Bool { scheme == .dark }

    /// Main content canvas: cool off-white `#F5F6F8` (Light) and obsidian `#101216` (Dark).
    var canvas: Color {
        dark ? Color(red: 0.063, green: 0.071, blue: 0.086) : Color(red: 0.961, green: 0.965, blue: 0.973)
    }

    /// Left navigation rail: cooler mist `#ECEEF2` (Light), obsidian rail `#121419` (Dark).
    var sidebar: Color {
        dark ? Color(red: 0.071, green: 0.078, blue: 0.098) : Color(red: 0.925, green: 0.933, blue: 0.949)
    }

    /// Primary surface container: pure `#FFFFFF` (Light), elevated `#171920` (Dark).
    var surface: Color {
        dark ? Color(red: 0.090, green: 0.098, blue: 0.125) : Color.white
    }

    /// Hero floating Liquid Glass pill surface matching Gemini.app's prompt capsule.
    var surfaceHero: Color {
        dark ? Color(red: 0.118, green: 0.129, blue: 0.169).opacity(0.90) : Color.white.opacity(0.94)
    }

    /// Subtle translucent hairline rim around glass cards & floating pills.
    var glassStroke: Color {
        dark ? Color.white.opacity(0.08) : Color.black.opacity(0.075)
    }

    /// Secondary chip & control pill fill: `#F2F4F7` (Light), subtle hover `white@0.08` (Dark).
    var surfaceChip: Color {
        dark ? Color.white.opacity(0.08) : Color(red: 0.949, green: 0.957, blue: 0.969)
    }

    /// Recessed well / nested row surface inside cards: `#F2F4F7` (Light), `#1E212B` (Dark).
    var surfaceElevated: Color {
        dark ? Color(red: 0.118, green: 0.129, blue: 0.169) : Color(red: 0.949, green: 0.957, blue: 0.969)
    }

    /// Hover fill for interactive pills and rows.
    var surfaceHover: Color {
        dark ? Color.white.opacity(0.12) : Color(red: 0.898, green: 0.910, blue: 0.933)
    }

    var segmentedTrackFill: Color {
        dark ? Color.white.opacity(0.07) : Color(red: 0.906, green: 0.914, blue: 0.933)
    }

    var segmentedThumbFill: Color {
        dark ? Color(red: 0.20, green: 0.22, blue: 0.26) : Color.white
    }

    var segmentedHoverFill: Color {
        dark ? Color.white.opacity(0.05) : Color.black.opacity(0.035)
    }

    /// Active rail item fill: subtle royal blue tint.
    var pillActive: Color {
        dark ? Color(red: 0.231, green: 0.510, blue: 0.965).opacity(0.18) : Color(red: 0.145, green: 0.388, blue: 0.922).opacity(0.12)
    }

    var pillActiveText: Color {
        dark ? Color(red: 0.576, green: 0.773, blue: 0.996) : Color(red: 0.145, green: 0.388, blue: 0.922)
    }

    /// Deep midnight-indigo ambient glow matching real `/Applications/Gemini.app` dark canvas.
    var glowPeak: Color {
        dark ? Color(red: 0.114, green: 0.200, blue: 0.447) : Color.clear
    }

    var glowSecondary: Color {
        dark ? Color(red: 0.075, green: 0.133, blue: 0.310) : Color.clear
    }

    var dividerSubtle: Color {
        dark ? Color.white.opacity(0.08) : Color.black.opacity(0.075)
    }

    // WCAG AA/AAA typography inks
    var textPrimary: Color {
        dark ? Color(red: 0.929, green: 0.937, blue: 0.953) : Color(red: 0.067, green: 0.094, blue: 0.153)
    }

    var textStrong: Color {
        dark ? Color.white : Color(red: 0.059, green: 0.090, blue: 0.165)
    }

    var textSecondary: Color {
        dark ? Color(red: 0.690, green: 0.706, blue: 0.737) : Color(red: 0.294, green: 0.333, blue: 0.388)
    }

    var textTertiary: Color {
        dark ? Color(red: 0.490, green: 0.506, blue: 0.541) : Color(red: 0.420, green: 0.447, blue: 0.502)
    }

    // Refined royal blue primary fill (#3B82F6 dark / #2563EB light)
    var primaryFill: Color {
        dark ? Color(red: 0.231, green: 0.510, blue: 0.965) : Color(red: 0.145, green: 0.388, blue: 0.922)
    }

    var onPrimary: Color {
        Color.white
    }

    var blue: Color {
        dark ? Color(red: 0.231, green: 0.510, blue: 0.965) : Color(red: 0.145, green: 0.388, blue: 0.922)
    }

    var indigo: Color {
        dark ? Color(red: 0.545, green: 0.580, blue: 0.976) : Color(red: 0.310, green: 0.275, blue: 0.898)
    }

    var teal: Color {
        dark ? Color(red: 0.290, green: 0.788, blue: 0.749) : Color(red: 0.051, green: 0.545, blue: 0.525)
    }

    var positive: Color {
        dark ? Color(red: 0.290, green: 0.788, blue: 0.749) : Color(red: 0.051, green: 0.545, blue: 0.525)
    }

    var warning: Color {
        dark ? Color(red: 0.965, green: 0.769, blue: 0.290) : Color(red: 0.663, green: 0.384, blue: 0.020)
    }

    var negative: Color {
        dark ? Color(red: 0.937, green: 0.443, blue: 0.427) : Color(red: 0.722, green: 0.165, blue: 0.137)
    }

    var purple: Color {
        dark ? Color(red: 0.545, green: 0.580, blue: 0.976) : Color(red: 0.310, green: 0.275, blue: 0.898)
    }

    var cardShadowColor: Color {
        dark ? Color.black.opacity(0.32) : Color.black.opacity(0.045)
    }

    var pillShadowColor: Color {
        dark ? Color.black.opacity(0.38) : Color.black.opacity(0.06)
    }

    enum BrandSparkle {
        static let blueTop = Color(red: 0.259, green: 0.522, blue: 0.957)
        static let blueBottom = Color(red: 0.180, green: 0.455, blue: 0.960)
        static let red = Color(red: 0.918, green: 0.263, blue: 0.208)
        static let yellow = Color(red: 0.984, green: 0.737, blue: 0.016)
        static let green = Color(red: 0.204, green: 0.659, blue: 0.325)
    }

    var cardBorderGradient: LinearGradient {
        if dark {
            return LinearGradient(
                colors: [Color.white.opacity(0.13), Color.white.opacity(0.04)],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            return LinearGradient(
                colors: [Color.black.opacity(0.075), Color.black.opacity(0.075)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    func tintFill(for tone: StatusTone) -> Color {
        let base = tone.color(in: self)
        switch tone {
        case .neutral:
            return dark ? Color.white.opacity(0.06) : Color.black.opacity(0.045)
        default:
            return base.opacity(dark ? 0.16 : 0.11)
        }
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
