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
