import SwiftUI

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
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let palette = GeminiPalette(scheme: colorScheme)
            let cornerRadius: CGFloat = compact ? 7 : 8
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let bg: Color = {
                switch kind {
                case .primary:
                    return palette.primaryFill.opacity(configuration.isPressed ? 0.82 : (isHovered ? 0.92 : 1.0))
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
                .font(.system(size: compact ? 12 : 13, weight: .medium))
                .foregroundStyle(fg)
                .padding(.horizontal, compact ? 11 : 14)
                .padding(.vertical, compact ? 5.5 : 7)
                .background {
                    shape.fill(bg)
                    if kind == .primary {
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.18), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        kind == .tonal ? palette.glassStroke : (kind == .primary ? Color.white.opacity(0.12) : Color.clear),
                        lineWidth: 0.75
                    )
                )
                .opacity(isEnabled ? 1.0 : 0.42)
                .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
                .animation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.22, dampingFraction: 0.82), value: configuration.isPressed)
                .animation(StudioMotion.easeInOut(reduceMotion: reduceMotion, duration: 0.14), value: isHovered)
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
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let palette = GeminiPalette(scheme: colorScheme)
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isHovered ? palette.textPrimary : palette.textSecondary)
                .frame(width: 28, height: 28)
                .background(
                    (configuration.isPressed || isHovered) ? palette.surfaceHover : palette.surfaceChip,
                    in: shape
                )
                .overlay(shape.strokeBorder(palette.glassStroke, lineWidth: 0.75))
                .opacity(isEnabled ? 1.0 : 0.42)
                .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
                .animation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.22, dampingFraction: 0.82), value: configuration.isPressed)
                .animation(StudioMotion.easeInOut(reduceMotion: reduceMotion, duration: 0.14), value: isHovered)
                .onHover { hovering in isHovered = hovering }
        }
    }
}
