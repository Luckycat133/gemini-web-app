import GeminiWebCoreKit
import SwiftUI

enum GeminiAppearanceMode: String, CaseIterable, Identifiable {
    case system = "Auto", light = "Light", dark = "Dark"
    var id: String { rawValue }
    var preferredColorScheme: ColorScheme? { self == .light ? .light : (self == .dark ? .dark : nil) }
    var symbol: String { self == .light ? "sun.max" : (self == .dark ? "moon" : "circle.lefthalf.filled") }
    func label(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .system: lang.text(zh: "自动", en: "Auto")
        case .light: lang.text(zh: "浅色", en: "Light")
        case .dark: lang.text(zh: "深色", en: "Dark")
        }
    }
}

struct GeminiPalette {
    let scheme: ColorScheme
    private var dark: Bool { scheme == .dark }
    private func pick(_ d: Color, _ l: Color) -> Color { dark ? d : l }

    var canvas: Color { pick(Color(red: 0.063, green: 0.071, blue: 0.086), Color(red: 0.961, green: 0.965, blue: 0.973)) }
    var sidebar: Color { pick(Color(red: 0.071, green: 0.078, blue: 0.098), Color(red: 0.925, green: 0.933, blue: 0.949)) }
    var surface: Color { pick(Color(red: 0.090, green: 0.098, blue: 0.125), .white) }
    var surfaceHero: Color { pick(Color(red: 0.118, green: 0.129, blue: 0.169).opacity(0.90), Color.white.opacity(0.94)) }
    var glassStroke: Color { pick(Color.white.opacity(0.08), Color.black.opacity(0.075)) }
    var surfaceChip: Color { pick(Color.white.opacity(0.08), Color(red: 0.949, green: 0.957, blue: 0.969)) }
    var surfaceElevated: Color { pick(Color(red: 0.118, green: 0.129, blue: 0.169), Color(red: 0.949, green: 0.957, blue: 0.969)) }
    var surfaceHover: Color { pick(Color.white.opacity(0.12), Color(red: 0.898, green: 0.910, blue: 0.933)) }
    var segmentedTrackFill: Color { pick(Color.white.opacity(0.07), Color(red: 0.906, green: 0.914, blue: 0.933)) }
    var segmentedThumbFill: Color { pick(Color(red: 0.20, green: 0.22, blue: 0.26), .white) }
    var segmentedHoverFill: Color { pick(Color.white.opacity(0.05), Color.black.opacity(0.035)) }
    var pillActive: Color { pick(Color(red: 0.231, green: 0.510, blue: 0.965).opacity(0.18), Color(red: 0.145, green: 0.388, blue: 0.922).opacity(0.12)) }
    var pillActiveText: Color { pick(Color(red: 0.576, green: 0.773, blue: 0.996), Color(red: 0.145, green: 0.388, blue: 0.922)) }
    var glowPeak: Color { pick(Color(red: 0.114, green: 0.200, blue: 0.447), .clear) }
    var glowSecondary: Color { pick(Color(red: 0.075, green: 0.133, blue: 0.310), .clear) }
    var dividerSubtle: Color { glassStroke }

    var textPrimary: Color { pick(Color(red: 0.929, green: 0.937, blue: 0.953), Color(red: 0.067, green: 0.094, blue: 0.153)) }
    var textStrong: Color { pick(.white, Color(red: 0.059, green: 0.090, blue: 0.165)) }
    var textSecondary: Color { pick(Color(red: 0.690, green: 0.706, blue: 0.737), Color(red: 0.294, green: 0.333, blue: 0.388)) }
    var textTertiary: Color { pick(Color(red: 0.490, green: 0.506, blue: 0.541), Color(red: 0.420, green: 0.447, blue: 0.502)) }

    var primaryFill: Color { blue }
    var onPrimary: Color { .white }
    var blue: Color { pick(Color(red: 0.231, green: 0.510, blue: 0.965), Color(red: 0.145, green: 0.388, blue: 0.922)) }
    var indigo: Color { pick(Color(red: 0.545, green: 0.580, blue: 0.976), Color(red: 0.310, green: 0.275, blue: 0.898)) }
    var teal: Color { pick(Color(red: 0.290, green: 0.788, blue: 0.749), Color(red: 0.051, green: 0.545, blue: 0.525)) }
    var positive: Color { teal }
    var warning: Color { pick(Color(red: 0.965, green: 0.769, blue: 0.290), Color(red: 0.663, green: 0.384, blue: 0.020)) }
    var negative: Color { pick(Color(red: 0.937, green: 0.443, blue: 0.427), Color(red: 0.722, green: 0.165, blue: 0.137)) }
    var purple: Color { indigo }
    var cardShadowColor: Color { pick(Color.black.opacity(0.32), Color.black.opacity(0.045)) }
    var pillShadowColor: Color { pick(Color.black.opacity(0.38), Color.black.opacity(0.06)) }

    enum BrandSparkle {
        static let blueTop = Color(red: 0.259, green: 0.522, blue: 0.957)
        static let blueBottom = Color(red: 0.180, green: 0.455, blue: 0.960)
        static let red = Color(red: 0.918, green: 0.263, blue: 0.208)
        static let yellow = Color(red: 0.984, green: 0.737, blue: 0.016)
        static let green = Color(red: 0.204, green: 0.659, blue: 0.325)
    }

    var cardBorderGradient: LinearGradient {
        LinearGradient(
            colors: dark ? [Color.white.opacity(0.13), Color.white.opacity(0.04)] : [Color.black.opacity(0.075), Color.black.opacity(0.075)],
            startPoint: .top, endPoint: .bottom
        )
    }

    func tintFill(for tone: StatusTone) -> Color {
        tone == .neutral ? pick(Color.white.opacity(0.06), Color.black.opacity(0.045)) : tone.color(in: self).opacity(dark ? 0.16 : 0.11)
    }
}

enum StatusTone {
    case positive, warning, negative, accent, neutral
    func color(in palette: GeminiPalette) -> Color {
        switch self {
        case .positive: palette.positive
        case .warning: palette.warning
        case .negative: palette.negative
        case .accent: palette.blue
        case .neutral: palette.textTertiary
        }
    }
}
