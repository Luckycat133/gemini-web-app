import SwiftUI

struct StudioSegmentedControl<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var badge: ((Option) -> Int?)? = nil
    var compact = false
    @Namespace private var thumbNamespace
    @State private var hoveredOption: Option?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let trackR: CGFloat = compact ? 8 : 9
        let thumbR: CGFloat = compact ? 5.5 : 6.5

        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option
                let isHovered = hoveredOption == option && !isSelected
                let count = badge?(option) ?? 0
                Button {
                    withAnimation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.24, dampingFraction: 0.86)) { selection = option }
                } label: {
                    HStack(spacing: 5) {
                        Text(label(option)).font(.system(size: compact ? 11.5 : 12.5, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        if count > 0 {
                            Text("\(count)").font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(palette.blue)
                                .padding(.horizontal, 5.5).padding(.vertical, 1).background(palette.blue.opacity(0.14), in: Capsule())
                        }
                    }
                    .padding(.horizontal, compact ? 10 : 13).padding(.vertical, compact ? 4.5 : 5.5)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: thumbR, style: .continuous).fill(palette.segmentedThumbFill)
                                .overlay(RoundedRectangle(cornerRadius: thumbR, style: .continuous).strokeBorder(palette.glassStroke.opacity(0.8), lineWidth: 0.5))
                                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.08), radius: 2.5, x: 0, y: 1)
                                .matchedGeometryEffect(id: "thumb", in: thumbNamespace)
                        } else if isHovered {
                            RoundedRectangle(cornerRadius: thumbR, style: .continuous).fill(palette.segmentedHoverFill)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: thumbR, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hoveredOption = $0 ? option : (hoveredOption == option ? nil : hoveredOption) }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: trackR, style: .continuous).fill(palette.segmentedTrackFill)
                .overlay(RoundedRectangle(cornerRadius: trackR, style: .continuous).strokeBorder(palette.glassStroke.opacity(0.75), lineWidth: 0.5))
        )
    }
}

struct StudioFilterPopover<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var minWidth: CGFloat = 148
    @State private var isPresented = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        Button { isPresented.toggle() } label: {
            HStack(spacing: 5) {
                Text(label(selection)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.textSecondary).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(palette.textTertiary)
            }
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(palette.surfaceChip))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.glassStroke, lineWidth: 0.5))
        }
        .buttonStyle(.plain).fixedSize()
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(options, id: \.self) { opt in
                    let selected = selection == opt
                    Button {
                        selection = opt
                        isPresented = false
                    } label: {
                        HStack(spacing: 8) {
                            Text(label(opt)).font(.system(size: 12.5, weight: selected ? .semibold : .regular)).foregroundStyle(palette.textPrimary)
                            Spacer(minLength: 12)
                            if selected { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.blue) }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selected ? palette.blue.opacity(0.12) : .clear))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(6).frame(minWidth: minWidth)
        }
    }
}

private struct StudioInputBox<Field: View>: View {
    let isFocused: Bool
    @State private var isHovered = false
    @ViewBuilder let field: () -> Field
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        field()
            .textFieldStyle(.plain)
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(palette.surfaceElevated, in: shape)
            .overlay(shape.strokeBorder(isFocused ? palette.blue : (isHovered ? palette.glassStroke.opacity(1.4) : palette.glassStroke), lineWidth: isFocused ? 1.5 : 0.75))
            .onHover { isHovered = $0 }
    }
}

struct StudioTextField: View {
    let placeholder: String
    @Binding var text: String
    var monospaced = false
    @FocusState private var isFocused: Bool

    var body: some View {
        StudioInputBox(isFocused: isFocused) {
            TextField(placeholder, text: $text).font(.system(size: 12.5, design: monospaced ? .monospaced : .default)).focused($isFocused)
        }
    }
}

struct StudioSecureField: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        StudioInputBox(isFocused: isFocused) {
            SecureField(placeholder, text: $text).font(.system(size: 12.5)).focused($isFocused)
        }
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
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(isFocused ? palette.blue : palette.textTertiary)
            TextField(placeholder, text: $text).textFieldStyle(.plain).font(.system(size: 12.5)).foregroundStyle(palette.textPrimary).focused($isFocused)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(palette.textTertiary) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 6.5)
        .background(palette.surfaceElevated, in: shape)
        .overlay(shape.strokeBorder(isFocused ? palette.blue : palette.glassStroke, lineWidth: isFocused ? 1.5 : 0.75))
    }
}

struct StudioToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var disabled = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).foregroundStyle(palette.textPrimary)
                if let subtitle, !subtitle.isEmpty { Text(subtitle).font(.system(size: 11.5)).foregroundStyle(palette.textSecondary) }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(palette.blue).disabled(disabled)
        }
        .padding(.vertical, 6).opacity(disabled ? 0.55 : 1.0)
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
        HStack(spacing: 0) {
            stepBtn("minus", disabled: value <= range.lowerBound, palette: palette) {
                value = max(range.lowerBound, step > 0 ? ((value - step) / step).rounded() * step : value - step)
            }
            Divider().frame(height: 14).overlay(palette.dividerSubtle)
            Text(format(value)).font(.system(size: 12, weight: .medium, design: .monospaced)).monospacedDigit()
                .foregroundStyle(palette.textPrimary).frame(minWidth: 46).padding(.horizontal, 6)
            Divider().frame(height: 14).overlay(palette.dividerSubtle)
            stepBtn("plus", disabled: value >= range.upperBound, palette: palette) {
                value = min(range.upperBound, step > 0 ? ((value + step) / step).rounded() * step : value + step)
            }
        }
        .studioSurface(palette, cornerRadius: 8)
    }

    private func stepBtn(_ icon: String, disabled: Bool, palette: GeminiPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(disabled ? palette.textTertiary : palette.textPrimary).frame(width: 26, height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(disabled)
    }
}
