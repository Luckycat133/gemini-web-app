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
