import FloewCore
import Foundation
import SwiftUI

/// Interactive Keep Awake panel rendered inside Floew's menu bar popover.
struct KeepAwakePopoverCard<Controller: KeepAwakeManaging>: View {
    @ObservedObject var controller: Controller
    @Binding var config: KeepAwakeConfig
    let language: AppLanguage
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var showUntilPicker = false
    @State private var untilDate: Date = KeepAwakePopoverCard.defaultUntilDate()
    @State private var showMoreOptions = false
    @State private var hoveringDisplayCapsule = false
    @State private var hoveringMoreOptions = false
    @State private var hoveringFooter = false

    private static var emeraldTint: Color { Color(red: 0.20, green: 0.80, blue: 0.48) }
    private static var warningAmber: Color { Color(red: 0.96, green: 0.62, blue: 0.16) }
    private static var errorCoral: Color { Color(red: 0.96, green: 0.36, blue: 0.36) }

    private var accent: Color {
        config.activeIconColor.swiftUIColor
    }

    private var isUntilActive: Bool {
        if case .until = controller.activeDuration, controller.isActive {
            return true
        }
        return false
    }

    private var activeUntilLabel: String? {
        if case .until(let h, let m) = controller.activeDuration, controller.isActive {
            return String(format: "%02d:%02d", h, m)
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let errorMessage = controller.lastError {
                errorBanner(message: errorMessage)
            }

            heroDeck

            telemetryStrip

            durationSection

            popoverDivider

            closedLidRow

            popoverDivider

            moreOptionsSection

            popoverDivider

            settingsFooterButton
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(SettingsTheme.surfaceFill(for: colorScheme))
                .shadow(
                    color: SettingsTheme.surfaceShadow(for: colorScheme),
                    radius: colorScheme == .light ? 5 : 0,
                    x: 0,
                    y: colorScheme == .light ? 1.5 : 0
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(SettingsTheme.surfaceStroke(for: colorScheme), lineWidth: 0.75)
        )
    }

    // MARK: - Top Interactive Hero

    private var heroDeck: some View {
        VStack(spacing: 10) {
            KeepAwakeDialView(
                controller: controller,
                iconStyle: config.activeIconStyle,
                iconColor: config.activeIconColor,
                language: language,
                diameter: 106
            )

            heroStatusPill

            if controller.isActive {
                sessionActionRow
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(heroAmbientFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(heroAmbientStroke, lineWidth: 0.75)
        )
        .animation(.easeOut(duration: 0.18), value: controller.isActive)
    }

    private var heroAmbientFill: Color {
        if controller.isPausedForLock {
            return Self.warningAmber.opacity(0.07)
        }
        if controller.isActive {
            return accent.opacity(0.085)
        }
        return Color.primary.opacity(0.03)
    }

    private var heroAmbientStroke: Color {
        if controller.isPausedForLock {
            return Self.warningAmber.opacity(0.22)
        }
        if controller.isActive {
            return accent.opacity(0.24)
        }
        return Color.primary.opacity(0.07)
    }

    @ViewBuilder
    private var heroStatusPill: some View {
        if controller.isPausedForLock {
            HStack(spacing: 5) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(language.t("Paused · Locked", id: "Jeda · Terkunci"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Self.warningAmber)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(Self.warningAmber.opacity(0.15))
            )
        } else if controller.isActive, let reason = controller.activationReason {
            HStack(spacing: 5) {
                Image(systemName: reason.symbolName)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(reason.badgeText(in: language))
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(accent)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(accent.opacity(0.14))
            )
        } else {
            Text(
                language.t(
                    "Default: \(config.defaultDuration.displayLabel(in: language))",
                    id: "Bawaan: \(config.defaultDuration.displayLabel(in: language))"
                )
            )
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private var sessionActionRow: some View {
        HStack(spacing: 6) {
            if controller.remainingSeconds != nil {
                PopoverActionChip(
                    title: "+15m",
                    tint: accent,
                    isDestructive: false
                ) {
                    controller.extend(byMinutes: 15)
                }
                .help(language.t("Extend session by 15 minutes", id: "Perpanjang sesi 15 menit"))

                PopoverActionChip(
                    title: "+1h",
                    tint: accent,
                    isDestructive: false
                ) {
                    controller.extend(byMinutes: 60)
                }
                .help(language.t("Extend session by 1 hour", id: "Perpanjang sesi 1 jam"))
            }

            PopoverActionChip(
                title: language.t("Stop", id: "Hentikan"),
                systemImage: "stop.fill",
                tint: Self.errorCoral,
                isDestructive: true
            ) {
                controller.stop()
            }
            .help(language.t("Stop Keep Awake", id: "Hentikan Keep Awake"))
        }
    }

    // MARK: - Live Telemetry Strip

    private var telemetryStrip: some View {
        HStack(spacing: 6) {
            powerTelemetryCapsule
            displaySleepCapsule
        }
    }

    private var isBatteryNearCutoff: Bool {
        guard !controller.environment.isOnACPower,
              let battery = controller.environment.batteryPercent,
              let cutoff = config.lowBatteryCutoffPercent else {
            return false
        }
        return battery <= cutoff + 10
    }

    private var powerSymbolName: String {
        if controller.environment.isOnACPower {
            return "bolt.fill"
        }
        guard let pct = controller.environment.batteryPercent else {
            return "battery.50percent"
        }
        switch pct {
        case 88...100: return "battery.100percent"
        case 63..<88:  return "battery.75percent"
        case 38..<63:  return "battery.50percent"
        case 13..<38:  return "battery.25percent"
        default:       return "battery.0percent"
        }
    }

    private var powerTelemetryText: String {
        if controller.environment.isOnACPower {
            if let pct = controller.environment.batteryPercent {
                return language.t("AC · \(pct)%", id: "Daya AC · \(pct)%")
            }
            return language.t("AC", id: "Daya AC")
        }
        if let pct = controller.environment.batteryPercent {
            return language.t("Battery \(pct)%", id: "Baterai \(pct)%")
        }
        return language.t("Battery", id: "Baterai")
    }

    private var powerTelemetryCapsule: some View {
        let iconTint: Color = {
            if isBatteryNearCutoff { return Self.warningAmber }
            if controller.environment.isOnACPower { return Self.emeraldTint }
            return .secondary
        }()

        return HStack(spacing: 5) {
            Image(systemName: powerSymbolName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(iconTint)
            Text(powerTelemetryText)
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(isBatteryNearCutoff ? Self.warningAmber : .primary.opacity(0.86))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(isBatteryNearCutoff ? Self.warningAmber.opacity(0.13) : Color.primary.opacity(0.065))
        )
        .overlay(
            Capsule()
                .stroke(
                    isBatteryNearCutoff ? Self.warningAmber.opacity(0.32) : Color.primary.opacity(0.08),
                    lineWidth: 0.75
                )
        )
        .help(
            isBatteryNearCutoff
                ? language.t(
                    "Battery is close to your auto-stop threshold.",
                    id: "Baterai mendekati batas henti otomatis."
                )
                : language.t("Current Mac power source", id: "Sumber daya Mac saat ini")
        )
    }

    private var displaySleepCapsule: some View {
        let allowsSleep = config.allowDisplaySleep
        let warnDisplaySleep = allowsSleep && controller.isActive
        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                config.allowDisplaySleep.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: allowsSleep ? "moon.zzz.fill" : "sun.max.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(
                        warnDisplaySleep ? Self.warningAmber : (allowsSleep ? .secondary : accent)
                    )
                Text(
                    allowsSleep
                        ? language.t("Display sleep", id: "Layar mati")
                        : language.t("Screen on", id: "Layar nyala")
                )
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(warnDisplaySleep ? Self.warningAmber : .primary.opacity(0.88))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(
                        warnDisplaySleep
                            ? Self.warningAmber.opacity(hoveringDisplayCapsule ? 0.20 : 0.13)
                            : (hoveringDisplayCapsule ? Color.primary.opacity(0.12) : Color.primary.opacity(0.065))
                    )
            )
            .overlay(
                Capsule()
                    .stroke(
                        warnDisplaySleep
                            ? Self.warningAmber.opacity(0.36)
                            : (hoveringDisplayCapsule ? Color.primary.opacity(0.18) : Color.primary.opacity(0.08)),
                        lineWidth: 0.75
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hoveringDisplayCapsule = $0 }
        .help(
            allowsSleep
                ? language.t(
                    "Display may dim while Mac stays awake. Click to keep screen on.",
                    id: "Layar boleh mati saat Mac tetap menyala. Klik agar layar tetap nyala."
                )
                : language.t(
                    "Keeping screen awake. Click to allow display sleep.",
                    id: "Menjaga layar tetap nyala. Klik untuk mengizinkan layar mati."
                )
        )
    }

    // MARK: - 4×2 Duration Grid & Inline Until Picker

    private var durationSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 4)

        return VStack(alignment: .leading, spacing: 7) {
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(KeepAwakeDuration.quickPresets, id: \.self) { preset in
                    let isSelected = controller.isActive && controller.activeDuration == preset
                    DurationPresetTile(
                        label: preset.shortLabel,
                        isSelected: isSelected,
                        accent: accent,
                        onAccentForeground: config.activeIconColor.onAccentForeground
                    ) {
                        if isSelected {
                            controller.stop()
                        } else {
                            withAnimation(.easeOut(duration: 0.16)) {
                                showUntilPicker = false
                            }
                            controller.start(duration: preset)
                        }
                    }
                    .help(preset.displayLabel(in: language))
                }

                DurationPresetTile(
                    label: activeUntilLabel ?? language.t("Until…", id: "Sampai…"),
                    isSelected: isUntilActive || showUntilPicker,
                    accent: accent,
                    onAccentForeground: config.activeIconColor.onAccentForeground
                ) {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showUntilPicker.toggle()
                        if showUntilPicker {
                            untilDate = Self.defaultUntilDate()
                        }
                    }
                }
                .help(language.t("Keep awake until a specific time", id: "Tetap menyala sampai waktu tertentu"))
            }

            if showUntilPicker {
                inlineUntilPicker
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var inlineUntilPicker: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(language.t("Stay awake until", id: "Menyala sampai"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                DatePicker(
                    "",
                    selection: $untilDate,
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
                .datePickerStyle(.stepperField)
                .controlSize(.small)
            }

            Spacer(minLength: 4)

            Button {
                let comps = Calendar.current.dateComponents([.hour, .minute], from: untilDate)
                let hour = comps.hour ?? 0
                let minute = comps.minute ?? 0
                controller.start(duration: .until(hour: hour, minute: minute))
                withAnimation(.easeOut(duration: 0.16)) {
                    showUntilPicker = false
                }
            } label: {
                Text(language.t("Start", id: "Mulai"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(config.activeIconColor.onAccentForeground)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(accent)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(accent.opacity(0.28), lineWidth: 0.75)
        )
    }

    // MARK: - Closed Lid & More Options

    private var closedLidBinding: Binding<Bool> {
        Binding(
            get: { controller.isClosedLidActive },
            set: { controller.setClosedLidEnabled($0) }
        )
    }

    private var closedLidRow: some View {
        HStack(alignment: .center, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        controller.isClosedLidActive
                            ? accent.opacity(0.18)
                            : Color.primary.opacity(0.075)
                    )
                    .frame(width: 24, height: 24)
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(controller.isClosedLidActive ? accent : .secondary)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                Text(language.t("Keep awake with lid closed", id: "Tetap menyala saat ditutup"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                Text(language.t("Requires administrator approval", id: "Perlu persetujuan admin"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Toggle("", isOn: closedLidBinding)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(accent)
        }
    }

    private var moreOptionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    showMoreOptions.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(language.t("More options", id: "Opsi lainnya"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.86))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showMoreOptions ? 90 : 0))
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringMoreOptions = $0 }
            .opacity(hoveringMoreOptions ? 1.0 : 0.9)

            if showMoreOptions {
                VStack(alignment: .leading, spacing: 8) {
                    compactOptionToggle(
                        title: language.t("Allow display sleep", id: "Izinkan layar mati"),
                        isOn: $config.allowDisplaySleep
                    )
                    compactOptionToggle(
                        title: language.t("Move pointer slightly", id: "Gerakkan kursor sedikit"),
                        isOn: $config.movePointerSlightly
                    )
                    compactOptionToggle(
                        title: language.t("Pause when locked", id: "Jeda saat terkunci"),
                        isOn: $config.pauseWhenLocked
                    )
                }
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func compactOptionToggle(title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)
            Spacer(minLength: 6)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(accent)
        }
    }

    // MARK: - Error Banner & Footer

    private func errorBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Self.errorCoral)
                .padding(.top, 1)

            Text(message)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button {
                controller.clearError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(language.t("Dismiss", id: "Tutup"))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Self.errorCoral.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Self.errorCoral.opacity(0.28), lineWidth: 0.75)
        )
    }

    private var settingsFooterButton: some View {
        Button(action: onOpenSettings) {
            HStack {
                Text(language.t("Keep Awake settings", id: "Pengaturan Keep Awake"))
                    .font(.system(size: 11.5, weight: .medium))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(hoveringFooter ? Color.primary : Color.primary.opacity(0.86))
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringFooter = $0 }
    }

    private var popoverDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(height: 0.75)
    }

    private static func defaultUntilDate() -> Date {
        let oneHourAhead = Date().addingTimeInterval(3600)
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: oneHourAhead)
        let roundedMinute = ((comps.minute ?? 0) / 5) * 5
        var rounded = comps
        rounded.minute = roundedMinute
        return calendar.date(from: rounded) ?? oneHourAhead
    }
}

// MARK: - Popover Subcomponents

private struct PopoverActionChip: View {
    let title: String
    var systemImage: String? = nil
    let tint: Color
    let isDestructive: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 8.5, weight: .bold))
                }
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
            }
            .foregroundStyle(isDestructive ? tint : .primary.opacity(0.92))
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(
                        isDestructive
                            ? tint.opacity(isHovering ? 0.22 : 0.13)
                            : Color.primary.opacity(isHovering ? 0.15 : 0.085)
                    )
            )
            .overlay(
                Capsule()
                    .stroke(
                        isDestructive
                            ? tint.opacity(0.32)
                            : Color.primary.opacity(0.11),
                        lineWidth: 0.75
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct DurationPresetTile: View {
    let label: String
    let isSelected: Bool
    let accent: Color
    let onAccentForeground: Color
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(isSelected ? onAccentForeground : .primary.opacity(0.88))
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(backgroundColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .stroke(borderColor, lineWidth: 0.75)
                )
                .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    private var backgroundColor: Color {
        if isSelected {
            return accent
        }
        return isHovering ? Color.primary.opacity(0.13) : Color.primary.opacity(0.07)
    }

    private var borderColor: Color {
        if isSelected {
            return Color.white.opacity(0.22)
        }
        return Color.primary.opacity(isHovering ? 0.15 : 0.08)
    }
}
