import AppKit
import SwiftUI
import FloewCore

/// Visual SF Symbol grid picker for choosing a Fast Launch preset's card icon.
struct PresetIconPicker: View {
    @Binding var selectedIcon: String?
    let fallbackIcon: String
    var language: AppLanguage = .english

    @State private var showCustomInput: Bool = false
    @State private var customText: String = ""

    private static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    private static let presets: [String] = [
        // Row 1
        "bolt.fill", "terminal.fill", "star.fill", "heart.fill",
        "flame.fill", "sparkles", "leaf.fill", "drop.fill", "snowflake",
        // Row 2
        "sun.max.fill", "moon.stars.fill", "cloud.fill", "mountain.2.fill",
        "circle.fill", "square.fill", "diamond.fill", "hexagon.fill", "infinity",
        // Row 3
        "command", "cpu", "memorychip", "gauge.medium",
        "fanblades.fill", "gearshape.fill", "waveform", "wand.and.stars", "key.fill",
        // Row 4
        "crown.fill", "gamecontroller.fill", "headphones", "music.note",
        "paperplane.fill", "paintbrush.fill", "book.fill", "pawprint.fill"
    ]

    private var activeSymbol: String {
        if let s = selectedIcon?.trimmingCharacters(in: .whitespacesAndNewlines),
           !s.isEmpty,
           NSImage(systemSymbolName: s, accessibilityDescription: nil) != nil {
            return s
        }
        return fallbackIcon
    }

    private var isCustomSelected: Bool {
        guard let s = selectedIcon?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
            return false
        }
        return !Self.presets.contains(s)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.1))
                        .frame(width: 34, height: 34)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 0.75)
                        .frame(width: 34, height: 34)
                    Image(systemName: activeSymbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(language.t("Preset icon", id: "Ikon preset"))
                        .font(.system(size: 13, weight: .semibold))
                    Text(language.t(
                        "Choose the icon shown on this Fast Launch card.",
                        id: "Pilih ikon yang tampil di kartu Fast Launch ini."
                    ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 9)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Self.presets, id: \.self) { symbol in
                    let isSelected = activeSymbol == symbol && !isCustomSelected
                    IconGridTile(
                        symbol: symbol,
                        isSelected: isSelected
                    ) {
                        selectedIcon = symbol
                        showCustomInput = false
                    }
                }

                IconGridTile(
                    symbol: "ellipsis",
                    isSelected: isCustomSelected || showCustomInput,
                    helpText: "Custom SF Symbol name"
                ) {
                    customText = isCustomSelected ? (selectedIcon ?? "") : ""
                    withAnimation(.easeOut(duration: 0.15)) {
                        showCustomInput.toggle()
                    }
                }
            }

            if showCustomInput {
                HStack(spacing: 8) {
                    TextField("SF Symbol name (e.g. swift, video.fill)", text: $customText)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: customText) { _, newValue in
                            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty,
                               NSImage(systemSymbolName: trimmed, accessibilityDescription: nil) != nil {
                                selectedIcon = trimmed
                            }
                        }
                    let trimmed = customText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        if NSImage(systemSymbolName: trimmed, accessibilityDescription: nil) != nil {
                            Image(systemName: trimmed)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Self.accentBlue)
                                .frame(width: 22)
                        } else {
                            Image(systemName: "questionmark.circle")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                                .help("Symbol not found")
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 4)
    }

    private struct IconGridTile: View {
        let symbol: String
        let isSelected: Bool
        var helpText: String? = nil
        let action: () -> Void

        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(tileFill)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(tileStroke, lineWidth: isSelected ? 1.5 : 0.75)
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                }
                .frame(height: 32)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(helpText ?? symbol)
            .onHover { hovering = $0 }
        }

        private var tileFill: Color {
            if isSelected {
                return PresetIconPicker.accentBlue.opacity(0.24)
            }
            return hovering ? Color.primary.opacity(0.12) : Color.primary.opacity(0.06)
        }

        private var tileStroke: Color {
            if isSelected {
                return Color(red: 0.28, green: 0.58, blue: 1.0)
            }
            return Color.primary.opacity(0.1)
        }
    }
}
