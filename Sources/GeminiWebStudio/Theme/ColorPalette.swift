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

    /// Main content canvas: soft cool off-white `#F4F5F7` (Light) and obsidian `#0F1012` (Dark).
    var canvas: Color {
        dark ? Color(red: 0.059, green: 0.063, blue: 0.071) : Color(red: 0.957, green: 0.961, blue: 0.969)
    }

    /// Left navigation rail: cooler mist `#ECEEF2` (Light), charcoal `#15171B` (Dark).
    var sidebar: Color {
        dark ? Color(red: 0.082, green: 0.090, blue: 0.106) : Color(red: 0.925, green: 0.933, blue: 0.949)
    }

    /// Primary surface container: crisp pure `#FFFFFF` (Light), elevated `#1A1C21` (Dark).
    var surface: Color {
        dark ? Color(red: 0.102, green: 0.110, blue: 0.129) : Color.white
    }

    /// Hero floating Liquid Glass pill surface matching Gemini.app's prompt capsule.
    var surfaceHero: Color {
        dark ? Color(red: 0.133, green: 0.145, blue: 0.173).opacity(0.88) : Color.white.opacity(0.92)
    }

    /// Subtle translucent hairline rim around glass cards & floating pills.
    var glassStroke: Color {
        dark ? Color.white.opacity(0.09) : Color.black.opacity(0.08)
    }

    /// Secondary chip & control pill fill: `#EAECEF` (Light), translucent glass `white@0.08` (Dark).
    var surfaceChip: Color {
        dark ? Color.white.opacity(0.08) : Color(red: 0.918, green: 0.925, blue: 0.937)
    }

    /// Nested row surface inside cards: `#F6F7F9` (Light), `#22252C` (Dark).
    var surfaceElevated: Color {
        dark ? Color(red: 0.133, green: 0.145, blue: 0.173) : Color(red: 0.965, green: 0.969, blue: 0.976)
    }

    /// Hover fill for interactive pills and rows.
    var surfaceHover: Color {
        dark ? Color.white.opacity(0.14) : Color(red: 0.886, green: 0.898, blue: 0.925)
    }

    /// Active rail item capsule fill: `#DFE4EE` (Light), `white@0.11` (Dark).
    var pillActive: Color {
        dark ? Color.white.opacity(0.11) : Color(red: 0.875, green: 0.894, blue: 0.933)
    }

    var pillActiveText: Color {
        dark ? Color(red: 0.945, green: 0.953, blue: 0.969) : Color(red: 0.067, green: 0.094, blue: 0.153)
    }

    /// Deep midnight-indigo ambient glow matching real `/Applications/Gemini.app` dark canvas.
    var glowPeak: Color {
        dark ? Color(red: 0.114, green: 0.200, blue: 0.447) : Color.clear
    }

    var glowSecondary: Color {
        dark ? Color(red: 0.075, green: 0.133, blue: 0.310) : Color.clear
    }

    var dividerSubtle: Color {
        dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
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

    // Near-black ink primary fill in Light Mode; crisp slate-white in Dark Mode
    var primaryFill: Color {
        dark ? Color(red: 0.910, green: 0.925, blue: 0.961) : Color(red: 0.067, green: 0.094, blue: 0.153)
    }

    var onPrimary: Color {
        dark ? Color(red: 0.059, green: 0.082, blue: 0.118) : Color.white
    }

    var blue: Color {
        dark ? Color(red: 0.478, green: 0.702, blue: 0.992) : Color(red: 0.145, green: 0.388, blue: 0.878)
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
