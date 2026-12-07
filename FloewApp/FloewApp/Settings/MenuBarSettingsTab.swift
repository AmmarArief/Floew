import FloewCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings → Menu bar: live popover mini-preview and drag-to-reorder feature
/// tabs with on/off toggles. Floew's sailboat menu bar mark is fixed.
struct MenuBarSettingsTab: View {
    @ObservedObject var settingsVM: SettingsStoreViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draggedTab: MenuBarFeatureTab?
    @State private var dropTarget: MenuBarFeatureTab?

    private var lang: AppLanguage { settingsVM.language }
    private var config: MenuBarConfig { settingsVM.menuBar }

    private var reorderAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.14)
            : .spring(response: 0.28, dampingFraction: 0.82)
    }

    var body: some View {
        SettingsScrollPage {
            header
            previewSection
            tabsSection
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(lang.t("Menu bar", id: "Menu bar"))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.primary)
            Text(lang.t(
                "Pick the features Floew shows in its menu bar panel and set their order.",
                id: "Pilih fitur yang tampil di panel menu bar Floew dan atur urutannya."
            ))
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Section 1: Live Preview

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                SettingsSectionHeading(lang.t("Live preview", id: "Pratinjau langsung"))
                Text(lang.t(
                    "Click Floew's icon in the menu bar to open the panel. Its tabs appear in this order, and the first enabled tab opens by default.",
                    id: "Klik ikon Floew di menu bar untuk membuka panel. Tab tampil sesuai urutan ini, dan tab aktif pertama terbuka secara default."
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 2)
            }

            SettingsCard(padding: 14) {
                MenuBarPopoverPreview(config: config, lang: lang)
            }
        }
    }

    // MARK: - Section 2: Feature Tabs

    private var tabsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SettingsSectionHeading(lang.t("Feature tabs", id: "Tab fitur"))
                Spacer()
                if config != .default {
                    SettingsPillButton(
                        title: lang.t("Reset order", id: "Kembalikan urutan"),
                        systemImage: "arrow.counterclockwise"
                    ) {
                        withAnimation(reorderAnimation) {
                            settingsVM.setMenuBar(.default)
                        }
                    }
                }
            }

            Text(lang.t(
                "Drag to reorder. Switch off anything you don't need. The top enabled tab opens first.",
                id: "Seret untuk mengubah urutan. Matikan yang tidak perlu. Tab aktif paling atas terbuka lebih dulu."
            ))
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 2)

            SettingsCard(padding: 8) {
                tabRows
            }
        }
        .animation(.easeOut(duration: 0.16), value: config != .default)
    }

    private var tabRows: some View {
        let firstVisible = config.visibleTabs.first
        let hasSingleEnabledTab = config.enabledTabs.count <= 1

        return VStack(spacing: 0) {
            ForEach(Array(config.tabOrder.enumerated()), id: \.element) { index, tab in
                if index > 0 {
                    SettingsDivider()
                        .padding(.leading, 30)
                }

                MenuBarTabRow(
                    tab: tab,
                    lang: lang,
                    isEnabled: config.isEnabled(tab),
                    isFirstEnabled: tab == firstVisible,
                    isLastEnabled: hasSingleEnabledTab && config.isEnabled(tab),
                    isDropTarget: dropTarget == tab,
                    canMoveUp: index > 0,
                    canMoveDown: index < config.tabOrder.count - 1,
                    onToggle: { isOn in
                        withAnimation(reorderAnimation) {
                            settingsVM.setMenuBar(settingsVM.menuBar.settingEnabled(isOn, for: tab))
                        }
                    },
                    onMoveUp: { nudge(tab, by: -1) },
                    onMoveDown: { nudge(tab, by: 1) }
                )
                .onDrag {
                    draggedTab = tab
                    return NSItemProvider(object: tab.rawValue as NSString)
                }
                .onDrop(
                    of: [.text],
                    delegate: MenuBarTabDropDelegate(
                        target: tab,
                        source: { draggedTab },
                        setIsTargeted: { targeted in
                            if targeted {
                                dropTarget = tab
                            } else if dropTarget == tab {
                                dropTarget = nil
                            }
                        },
                        move: { source, destination in
                            moveDraggedTab(source, onto: destination)
                        },
                        finish: {
                            draggedTab = nil
                            dropTarget = nil
                        }
                    )
                )
            }
        }
        .onDisappear {
            draggedTab = nil
            dropTarget = nil
        }
    }

    private func nudge(_ tab: MenuBarFeatureTab, by delta: Int) {
        let updated = settingsVM.menuBar.nudging(tab: tab, by: delta)
        guard updated != settingsVM.menuBar else { return }
        withAnimation(reorderAnimation) {
            settingsVM.setMenuBar(updated)
        }
    }

    private func moveDraggedTab(_ source: MenuBarFeatureTab, onto destination: MenuBarFeatureTab) {
        guard let destinationIndex = settingsVM.menuBar.tabOrder.firstIndex(of: destination) else { return }
        let updated = settingsVM.menuBar.moving(tab: source, to: destinationIndex)
        guard updated != settingsVM.menuBar else { return }
        withAnimation(reorderAnimation) {
            settingsVM.setMenuBar(updated)
        }
    }
}

// MARK: - Drag & Drop

/// Live reorder on hover: mirrors the native SwiftUI list reorder pattern and
/// pushes the new order through `MenuBarConfig.moving(tab:to:)`.
private struct MenuBarTabDropDelegate: DropDelegate {
    let target: MenuBarFeatureTab
    let source: () -> MenuBarFeatureTab?
    let setIsTargeted: (Bool) -> Void
    let move: (MenuBarFeatureTab, MenuBarFeatureTab) -> Void
    let finish: () -> Void

    func validateDrop(info: DropInfo) -> Bool {
        source() != nil
    }

    func dropEntered(info: DropInfo) {
        setIsTargeted(true)
        guard let sourceTab = source(), sourceTab != target else { return }
        move(sourceTab, target)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        setIsTargeted(false)
    }

    func performDrop(info: DropInfo) -> Bool {
        if let sourceTab = source(), sourceTab != target {
            move(sourceTab, target)
        }
        finish()
        return true
    }
}

// MARK: - Reorderable Row

private struct MenuBarTabRow: View {
    let tab: MenuBarFeatureTab
    let lang: AppLanguage
    let isEnabled: Bool
    let isFirstEnabled: Bool
    let isLastEnabled: Bool
    let isDropTarget: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onToggle: (Bool) -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 12)
                .help(lang.t("Drag to reorder", id: "Seret untuk mengubah urutan"))

            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(SettingsTheme.accentBlue.opacity(isEnabled ? 0.14 : 0.07))
                    .frame(width: 26, height: 26)
                Image(systemName: tab.symbolName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isEnabled ? SettingsTheme.accentBlue : Color.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tab.title(in: lang))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if isFirstEnabled {
                        Text(lang.t("Default", id: "Bawaan"))
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(SettingsTheme.accentBlue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(SettingsTheme.accentBlue.opacity(0.14)))
                    }
                }

                Text(tab.subtitle(in: lang))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .opacity(isEnabled ? 1 : 0.55)

            Spacer(minLength: 8)

            HStack(spacing: 1) {
                ReorderArrowButton(
                    symbol: "chevron.up",
                    label: lang.t("Move up", id: "Naikkan"),
                    isDisabled: !canMoveUp,
                    action: onMoveUp
                )
                ReorderArrowButton(
                    symbol: "chevron.down",
                    label: lang.t("Move down", id: "Turunkan"),
                    isDisabled: !canMoveDown,
                    action: onMoveDown
                )
            }

            Toggle("", isOn: Binding(get: { isEnabled }, set: onToggle))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(SettingsTheme.accentBlue)
                .disabled(isLastEnabled)
                .help(isLastEnabled
                    ? lang.t("At least one tab must stay on.", id: "Minimal satu tab harus tetap aktif.")
                    : "")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isFirstEnabled ? SettingsTheme.accentBlue.opacity(0.10) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isDropTarget ? SettingsTheme.accentBlue.opacity(0.85) : Color.clear, lineWidth: 1.2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(.easeOut(duration: 0.14), value: isFirstEnabled)
    }
}

private struct ReorderArrowButton: View {
    let symbol: String
    let label: String
    let isDisabled: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 19, height: 19)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(hovering && !isDisabled ? Color.primary.opacity(0.10) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.3 : 1)
        .help(label)
        .accessibilityLabel(label)
        .onHover { hovering = $0 }
    }
}

// MARK: - Live Mini Preview

private struct MenuBarPopoverPreview: View {
    let config: MenuBarConfig
    let lang: AppLanguage

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.14)
            : .spring(response: 0.28, dampingFraction: 0.82)
    }

    private var firstTab: MenuBarFeatureTab? { config.visibleTabs.first }

    private var popoverFill: Color {
        colorScheme == .light ? .white : Color(red: 0.10, green: 0.11, blue: 0.16)
    }

    private var barFill: Color {
        colorScheme == .light ? Color.white.opacity(0.90) : Color.black.opacity(0.50)
    }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: colorScheme == .light
                    ? [Color(red: 0.78, green: 0.86, blue: 0.98), Color(red: 0.90, green: 0.94, blue: 1.0)]
                    : [Color(red: 0.09, green: 0.11, blue: 0.19), Color(red: 0.05, green: 0.06, blue: 0.10)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 0) {
                menuBarStrip

                HStack(spacing: 0) {
                    Spacer()
                    PreviewCaret()
                        .fill(popoverFill)
                        .frame(width: 14, height: 7)
                        .padding(.trailing, 14)
                        .padding(.bottom, -1)
                }

                popoverCard
                    .frame(width: 208)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 2)
            }
            .padding(11)
        }
        .frame(height: 238)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(SettingsTheme.surfaceStroke(for: colorScheme), lineWidth: 0.75)
        )
        .accessibilityHidden(true)
    }

    private var menuBarStrip: some View {
        HStack(spacing: 6) {
            Image(systemName: "apple.logo")
                .font(.system(size: 8.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.55))
            Text("Floew")
                .font(.system(size: 7.5, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.60))
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.primary.opacity(0.16))
                .frame(width: 15, height: 2.5)
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.primary.opacity(0.12))
                .frame(width: 11, height: 2.5)

            Spacer(minLength: 6)

            Image(systemName: "wifi")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.primary.opacity(0.65))
            Image(systemName: "battery.100")
                .font(.system(size: 10.5))
                .foregroundStyle(.primary.opacity(0.65))

            floewMenuBarIcon
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(barFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.6)
        )
    }

    private var floewMenuBarIcon: some View {
        Image("MenuBarIcon")
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: 13, height: 9)
            .foregroundStyle(.white)
            .frame(width: 24, height: 17)
            .background(
                Capsule()
                    .fill(SettingsTheme.accentBlue)
                    .shadow(color: SettingsTheme.accentBlue.opacity(0.35), radius: 3, y: 1)
            )
    }

    private var popoverCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image("FloewBrandMark")
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 30, height: 20)
                .foregroundStyle(.primary.opacity(0.90))

            HStack(spacing: 3) {
                ForEach(config.visibleTabs) { tab in
                    let isFirst = tab == firstTab
                    Image(systemName: tab.symbolName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isFirst ? .white : Color.primary.opacity(0.55))
                        .frame(maxWidth: .infinity)
                        .frame(height: 21)
                        .background(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(isFirst ? SettingsTheme.accentBlue : Color.primary.opacity(0.06))
                        )
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .animation(animation, value: config.visibleTabs)

            Text(firstTab?.sectionTitle(in: lang) ?? "")
                .font(.system(size: 8, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 5) {
                skeletonBar(widthFraction: 1.0, height: 9)
                skeletonBar(widthFraction: 0.72, height: 9)
                skeletonBar(widthFraction: 0.46, height: 7)
            }
            .padding(.top, 1)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.6)

            HStack(spacing: 0) {
                Text(lang.t("Settings", id: "Pengaturan"))
                Spacer(minLength: 6)
                Text(lang.t("Quit", id: "Keluar"))
            }
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(popoverFill)
                .shadow(color: Color.black.opacity(colorScheme == .light ? 0.16 : 0.42), radius: 8, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.6)
        )
        .animation(animation, value: config.visibleTabs)
    }

    private func skeletonBar(widthFraction: CGFloat, height: CGFloat) -> some View {
        GeometryReader { geo in
            RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                .fill(Color.primary.opacity(0.09))
                .frame(width: geo.size.width * widthFraction, height: height)
        }
        .frame(height: height)
    }
}

private struct PreviewCaret: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
