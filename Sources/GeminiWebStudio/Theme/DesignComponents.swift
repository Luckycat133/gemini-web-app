import AppKit
import SwiftUI

extension NSPasteboard {
    static func copyString(_ text: String) {
        general.clearContents()
        general.setString(text, forType: .string)
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .followsWindowActiveState

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blendingMode
        v.state = state
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.blendingMode = blendingMode
        v.state = state
    }
}

struct GeminiSparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX, cy = rect.midY, r = min(rect.width, rect.height) * 0.46
        let c1 = r * 0.34, c2 = r * 0.11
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
            GeminiSparkleShape().fill(LinearGradient(colors: [GeminiPalette.BrandSparkle.blueTop, GeminiPalette.BrandSparkle.blueBottom], startPoint: .topTrailing, endPoint: .bottomTrailing))
            RadialGradient(colors: [GeminiPalette.BrandSparkle.red, .clear], center: UnitPoint(x: 0.50, y: 0.08), startRadius: 0, endRadius: size * 0.54)
            RadialGradient(colors: [GeminiPalette.BrandSparkle.yellow, .clear], center: UnitPoint(x: 0.08, y: 0.50), startRadius: 0, endRadius: size * 0.50)
            RadialGradient(colors: [GeminiPalette.BrandSparkle.green, .clear], center: UnitPoint(x: 0.50, y: 0.92), startRadius: 0, endRadius: size * 0.52)
        }
        .clipShape(GeminiSparkleShape()).frame(width: size, height: size)
    }
}

struct InlineStatusDot: View {
    let text: String
    let tone: StatusTone
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        HStack(spacing: 5) {
            Circle().fill(tone.color(in: palette)).frame(width: 6, height: 6)
            Text(text).font(.system(size: 12)).foregroundStyle(tone == .neutral ? palette.textTertiary : palette.textSecondary)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
    }
}

struct StatusBadge: View {
    let text: String
    let tone: StatusTone
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let accent = tone.color(in: palette)
        HStack(spacing: 5) {
            Circle().fill(accent).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(tone == .neutral ? palette.textSecondary : palette.textPrimary)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 8.5).padding(.vertical, 3.5)
        .background(palette.tintFill(for: tone), in: Capsule())
        .overlay(Capsule().strokeBorder(accent.opacity(tone == .neutral ? 0.14 : 0.25), lineWidth: 0.5))
    }
}

enum GeminiPillKind { case primary, tonal, ghost, destructive }

struct GeminiPillButtonStyle: ButtonStyle {
    let kind: GeminiPillKind
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, kind: kind, compact: compact)
    }

    private struct PillButtonBody: View {
        let configuration: Configuration
        let kind: GeminiPillKind
        let compact: Bool
        @State private var isHovered = false
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let palette = GeminiPalette(scheme: colorScheme)
            let shape = RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
            let bg: Color = switch kind {
            case .primary: palette.primaryFill.opacity(configuration.isPressed ? 0.82 : (isHovered ? 0.92 : 1.0))
            case .tonal: (configuration.isPressed || isHovered) ? palette.surfaceHover : palette.surfaceChip
            case .ghost: (configuration.isPressed || isHovered) ? palette.surfaceChip : .clear
            case .destructive: palette.negative.opacity(configuration.isPressed ? 0.26 : (isHovered ? 0.20 : 0.14))
            }
            let fg: Color = switch kind {
            case .primary: palette.onPrimary
            case .tonal: palette.textPrimary
            case .ghost: palette.blue
            case .destructive: palette.negative
            }
            configuration.label
                .font(.system(size: compact ? 12 : 13, weight: .medium)).foregroundStyle(fg)
                .padding(.horizontal, compact ? 11 : 14).padding(.vertical, compact ? 5.5 : 7)
                .background {
                    shape.fill(bg)
                    if kind == .primary { shape.fill(LinearGradient(colors: [Color.white.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom)) }
                }
                .overlay(shape.strokeBorder(kind == .tonal ? palette.glassStroke : (kind == .primary ? Color.white.opacity(0.12) : .clear), lineWidth: 0.75))
                .opacity(isEnabled ? 1.0 : 0.42)
                .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
                .animation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.22, dampingFraction: 0.82), value: configuration.isPressed)
                .animation(StudioMotion.easeInOut(reduceMotion: reduceMotion, duration: 0.14), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

extension ButtonStyle where Self == GeminiPillButtonStyle {
    static var geminiPrimary: Self { .init(kind: .primary) }
    static var geminiTonal: Self { .init(kind: .tonal) }
    static var geminiGhost: Self { .init(kind: .ghost) }
    static var geminiDestructive: Self { .init(kind: .destructive) }
    static var geminiPrimaryCompact: Self { .init(kind: .primary, compact: true) }
    static var geminiTonalCompact: Self { .init(kind: .tonal, compact: true) }
}

struct GeminiIconCircleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { IconCircleBody(configuration: configuration) }

    private struct IconCircleBody: View {
        let configuration: Configuration
        @State private var isHovered = false
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let palette = GeminiPalette(scheme: colorScheme)
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            configuration.label
                .font(.system(size: 13, weight: .medium)).foregroundStyle(isHovered ? palette.textPrimary : palette.textSecondary)
                .frame(width: 28, height: 28)
                .background((configuration.isPressed || isHovered) ? palette.surfaceHover : palette.surfaceChip, in: shape)
                .overlay(shape.strokeBorder(palette.glassStroke, lineWidth: 0.75))
                .opacity(isEnabled ? 1.0 : 0.42)
                .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
                .animation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.22, dampingFraction: 0.82), value: configuration.isPressed)
                .animation(StudioMotion.easeInOut(reduceMotion: reduceMotion, duration: 0.14), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}
