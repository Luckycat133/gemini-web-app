import SwiftUI

struct StudioSegmentedControl<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var badge: ((Option) -> Int?)? = nil
    var compact: Bool = false

    @Namespace private var thumbNamespace
    @State private var hoveredOption: Option?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let isDark = colorScheme == .dark
        let trackRadius: CGFloat = compact ? 8 : 9
        let thumbRadius: CGFloat = compact ? 5.5 : 6.5
        let trackFill = isDark
            ? Color.white.opacity(0.07)
            : Color(red: 0.906, green: 0.914, blue: 0.933)
        let thumbFill = isDark
            ? Color(red: 0.20, green: 0.22, blue: 0.26)
            : Color.white

        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option
                let isHovered = hoveredOption == option && !isSelected
                let count = badge?(option) ?? 0

                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(label(option))
                            .font(.system(size: compact ? 11.5 : 12.5, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.blue)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(palette.blue.opacity(0.14), in: Capsule())
                        }
                    }
                    .padding(.horizontal, compact ? 10 : 13)
                    .padding(.vertical, compact ? 4.5 : 5.5)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                .fill(thumbFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                        .strokeBorder(palette.glassStroke.opacity(0.8), lineWidth: 0.5)
                                )
                                .shadow(
                                    color: Color.black.opacity(isDark ? 0.30 : 0.08),
                                    radius: 2.5,
                                    x: 0,
                                    y: 1
                                )
                                .matchedGeometryEffect(id: "thumb", in: thumbNamespace)
                        } else if isHovered {
                            RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                .fill(isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.035))
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: thumbRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredOption = hovering ? option : (hoveredOption == option ? nil : hoveredOption)
                }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                .fill(trackFill)
                .overlay(
                    RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                        .strokeBorder(palette.glassStroke.opacity(0.75), lineWidth: 0.5)
                )
        )
    }
}

struct StudioTextField: View {
    let placeholder: String
    @Binding var text: String
    var monospaced: Bool = false

    @FocusState private var isFocused: Bool
    @State private var isHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, design: monospaced ? .monospaced : .default))
            .foregroundStyle(palette.textPrimary)
            .focused($isFocused)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(palette.surfaceElevated, in: shape)
            .overlay(
                shape.strokeBorder(
                    isFocused ? palette.blue : (isHovered ? palette.glassStroke.opacity(1.4) : palette.glassStroke),
                    lineWidth: isFocused ? 1.5 : 0.75
                )
            )
            .onHover { hovering in isHovered = hovering }
    }
}

struct StudioSecureField: View {
    let placeholder: String
    @Binding var text: String

    @FocusState private var isFocused: Bool
    @State private var isHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        SecureField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(palette.textPrimary)
            .focused($isFocused)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(palette.surfaceElevated, in: shape)
            .overlay(
                shape.strokeBorder(
                    isFocused ? palette.blue : (isHovered ? palette.glassStroke.opacity(1.4) : palette.glassStroke),
                    lineWidth: isFocused ? 1.5 : 0.75
                )
            )
            .onHover { hovering in isHovered = hovering }
    }
}

struct StudioSearchField: View {
    let placeholder: String
    @Binding var text: String

    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isFocused ? palette.blue : palette.textTertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(palette.textPrimary)
                .focused($isFocused)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6.5)
        .background(palette.surfaceElevated, in: shape)
        .overlay(
            shape.strokeBorder(
                isFocused ? palette.blue : palette.glassStroke,
                lineWidth: isFocused ? 1.5 : 0.75
            )
        )
    }
}

struct StudioToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var disabled: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(palette.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(palette.blue)
                .disabled(disabled)
        }
        .padding(.vertical, 6)
        .opacity(disabled ? 0.55 : 1.0)
    }
}

struct StudioStepperControl: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        HStack(spacing: 0) {
            Button {
                value = max(range.lowerBound, (value - step).roundedToStep(step))
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(value <= range.lowerBound ? palette.textTertiary : palette.textPrimary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(value <= range.lowerBound)

            Divider()
                .frame(height: 14)
                .overlay(palette.dividerSubtle)

            Text(format(value))
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
                .frame(minWidth: 46)
                .padding(.horizontal, 6)

            Divider()
                .frame(height: 14)
                .overlay(palette.dividerSubtle)

            Button {
                value = min(range.upperBound, (value + step).roundedToStep(step))
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(value >= range.upperBound ? palette.textTertiary : palette.textPrimary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(value >= range.upperBound)
        }
        .background(palette.surfaceElevated, in: shape)
        .overlay(shape.strokeBorder(palette.glassStroke, lineWidth: 0.75))
    }
}

private extension Double {
    func roundedToStep(_ step: Double) -> Double {
        guard step > 0 else { return self }
        return (self / step).rounded() * step
    }
}
