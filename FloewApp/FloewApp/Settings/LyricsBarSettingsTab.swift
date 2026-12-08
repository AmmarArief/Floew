import FloewCore
import Foundation
import SwiftUI

/// Settings → Lyrics Bar: an interactive live preview studio plus the trigger,
/// appearance, hover, source and cache controls that shape the menu bar pill.
struct LyricsBarSettingsTab<Controller: LyricsBarManaging>: View {
    @ObservedObject var settingsVM: SettingsStoreViewModel
    @ObservedObject var controller: Controller

    @State private var previewSurface: LyricsPreviewSurface = .dark
    @State private var previewHover: CGPoint?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var lang: AppLanguage { settingsVM.language }
    private var config: LyricsBarConfig { controller.config }

    private var isPreviewHovering: Bool { previewHover != nil }

    var body: some View {
        SettingsScrollPage {
            headerSection
            previewSection
            triggerSection
            appearanceSection
            hoverSection
            sourcesSection
        }
        .task {
            controller.refreshCacheStats()
        }
    }

    private func update(_ mutate: (inout LyricsBarConfig) -> Void) {
        controller.updateConfig(mutate)
    }

    private func boolBinding(_ keyPath: WritableKeyPath<LyricsBarConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: { controller.config[keyPath: keyPath] },
            set: { newValue in update { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func doubleBinding(_ keyPath: WritableKeyPath<LyricsBarConfig, Double>) -> Binding<Double> {
        Binding(
            get: { controller.config[keyPath: keyPath] },
            set: { newValue in update { $0[keyPath: keyPath] = newValue } }
        )
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(lang.t("Lyrics Bar", id: "Lyrics Bar"))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.primary)
            Text(
                lang.t(
                    "Sing along from the menu bar. Tune the pill, test click-through below, and choose where lyrics come from.",
                    id: "Nyanyi bareng dari menu bar. Atur pill-nya, uji click-through di bawah, dan pilih sumber liriknya."
                )
            )
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 2)
    }

    // MARK: - Live Preview Studio

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                surfaceSwitcher
                Spacer(minLength: 8)
                SettingsPillButton(
                    title: controller.isVisible
                        ? lang.t("Lyrics Bar: ON", id: "Lyrics Bar: AKTIF")
                        : lang.t("Lyrics Bar: OFF", id: "Lyrics Bar: MATI"),
                    systemImage: controller.isVisible ? "eye.fill" : "eye.slash"
                ) {
                    controller.toggleVisibility()
                }
            }

            previewCanvas
        }
    }

    private var surfaceSwitcher: some View {
        HStack(spacing: 3) {
            ForEach(LyricsPreviewSurface.allCases) { surface in
                let isSelected = previewSurface == surface
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        previewSurface = surface
                        previewHover = nil
                    }
                } label: {
                    Text(surface.title(in: lang))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : Color.primary.opacity(0.8))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? SettingsTheme.accentBlue : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(surface.title(in: lang))
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.1), lineWidth: 0.75)
        )
        .fixedSize()
    }

    private var previewCanvas: some View {
        GeometryReader { geo in
            let notchWidth = min(104, geo.size.width * 0.18)
            let rightEdgeBeforeNotch = max(240, geo.size.width * 0.68)
            let pillWidth = max(210, rightEdgeBeforeNotch - 44)

            ZStack(alignment: .top) {
                previewWallpaper

                previewMenuItems
                    .frame(width: geo.size.width, height: 30)
                    .frame(maxHeight: .infinity, alignment: .top)

                previewPillRow(width: pillWidth)
                    .frame(width: geo.size.width, height: 30)
                    .frame(maxHeight: .infinity, alignment: .top)

                UnevenRoundedRectangle(
                    bottomLeadingRadius: 9,
                    bottomTrailingRadius: 9,
                    style: .continuous
                )
                .fill(Color.black)
                .frame(width: notchWidth, height: 18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, rightEdgeBeforeNotch + 10)

                Text(
                    config.hoverMode == .cursorSpotlight
                        ? lang.t(
                            "Move your cursor over the pill to test Cursor Spotlight.",
                            id: "Gerakkan kursor di atas pill untuk menguji Cursor Spotlight."
                        )
                        : lang.t(
                            "Move your cursor over the pill to test Hide Entire Bar.",
                            id: "Gerakkan kursor di atas pill untuk menguji Sembunyikan Seluruh Bar."
                        )
                )
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(previewCaptionColor)
                .padding(.top, 52)
                .multilineTextAlignment(.center)
                .frame(width: geo.size.width)
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.black.opacity(0.18), lineWidth: 0.75)
            )
        }
        .frame(height: 132)
    }

    private var previewWallpaper: some View {
        Group {
            switch previewSurface {
            case .dark:
                LinearGradient(
                    colors: [Color(white: 0.10), Color(white: 0.17)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .light:
                LinearGradient(
                    colors: [Color(white: 0.97), Color(white: 0.86)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .wallpaper:
                LinearGradient(
                    colors: [
                        Color(red: 0.09, green: 0.17, blue: 0.52),
                        Color(red: 0.26, green: 0.19, blue: 0.66),
                        Color(red: 0.13, green: 0.28, blue: 0.72)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private var previewMenuItems: some View {
        HStack(spacing: 13) {
            Image(systemName: "apple.logo")
                .font(.system(size: 11, weight: .medium))
            Text("Herdr")
                .fontWeight(.semibold)
            ForEach(["File", "Edit", "View", "Window", "Help"], id: \.self) { item in
                Text(item)
            }
            Spacer(minLength: 6)
            Image(systemName: "wifi")
                .font(.system(size: 10, weight: .medium))
            Image(systemName: "battery.75")
                .font(.system(size: 11, weight: .medium))
        }
        .font(.system(size: 10.5))
        .foregroundStyle(previewMenuBarForeground)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(previewMenuBarBackground)
        .clipped()
    }

    private func previewPillRow(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            previewPill(width: width)
                .mask {
                    if config.hoverMode == .cursorSpotlight {
                        spotlightMask
                    } else {
                        Rectangle().fill(Color.white)
                    }
                }
                .opacity(config.hoverMode == .hideEntireBar && isPreviewHovering ? 0.08 : config.pillOpacity)
                .animation(.easeOut(duration: 0.18), value: isPreviewHovering)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        previewHover = point
                    case .ended:
                        previewHover = nil
                    }
                }
            Spacer(minLength: 0)
        }
        .padding(.leading, 36)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var spotlightMask: some View {
        ZStack {
            Rectangle().fill(Color.white)
            if let point = previewHover {
                let radius = max(12, CGFloat(config.spotlightRadius))
                Circle()
                    .frame(width: radius * 2, height: radius * 2)
                    .position(point)
                    .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
    }

    private func previewPill(width: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let cycle: Double = 9
            let progress = reduceMotion
                ? 0.42
                : time.truncatingRemainder(dividingBy: cycle) / cycle
            pillBody(width: width, progress: progress, time: time)
        }
        .frame(width: width, height: 30)
    }

    private func pillBody(width: CGFloat, progress: Double, time: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return HStack(spacing: 7) {
            previewVisualizer(time: time)

            karaokeText(progress: progress)
                .layoutPriority(1)

            Spacer(minLength: 6)

            if config.showTrackTitle {
                Text("Heaven · Afgan")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(pillForeground.opacity(0.62))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .foregroundStyle(pillForeground)
        .padding(.horizontal, 11)
        .padding(.bottom, config.showProgressHairline ? 2 : 0)
        .frame(width: width, height: 30)
        .background(pillBackground)
        .clipShape(shape)
        .overlay(
            shape.stroke(Color.white.opacity(0.14), lineWidth: 0.75)
        )
        .overlay(alignment: .bottom) {
            if config.showProgressHairline {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(pillForeground.opacity(0.16))
                        Capsule()
                            .fill(pillForeground.opacity(0.85))
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 1.5)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
            }
        }
    }

    private func karaokeText(progress: Double) -> some View {
        let sample = "Inside my head, you're all I see"
        return Text(sample)
            .font(.system(size: 10.5, weight: .medium))
            .lineLimit(1)
            .truncationMode(.tail)
            .foregroundStyle(pillForeground.opacity(0.4))
            .overlay {
                Text(sample)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(pillForeground)
                    .mask(alignment: .leading) {
                        Rectangle()
                            .scaleEffect(x: max(progress, 0.001), anchor: .leading)
                    }
            }
    }

    @ViewBuilder
    private func previewVisualizer(time: Double) -> some View {
        switch config.visualizerStyle {
        case .bars:
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    let phase = time * 3.1 + Double(index) * 0.9
                    Capsule()
                        .frame(width: 2, height: 3 + 7 * (0.5 + 0.5 * sin(phase)))
                }
            }
            .frame(width: 14, height: 11)
        case .wave:
            Canvas { context, size in
                var path = Path()
                let mid = size.height / 2
                for step in 0...12 {
                    let x = size.width * CGFloat(step) / 12
                    let y = mid + sin(Double(step) * 0.9 + time * 4) * 3.2
                    if step == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                context.stroke(path, with: .color(pillForeground), lineWidth: 1.3)
            }
            .frame(width: 16, height: 11)
        case .dots:
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    let pulse = 0.4 + 0.6 * abs(sin(time * 3 + Double(index) * 0.7))
                    Circle()
                        .fill(pillForeground.opacity(pulse))
                        .frame(width: 3, height: 3)
                }
            }
            .frame(width: 15, height: 11)
        case .off:
            EmptyView()
        }
    }

    private var pillBackground: some ShapeStyle {
        switch config.theme {
        case .albumGlow:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.38, green: 0.18, blue: 0.62).opacity(0.92),
                        Color(red: 0.16, green: 0.13, blue: 0.34).opacity(0.96)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        case .frostedGlass:
            return AnyShapeStyle(.ultraThinMaterial)
        case .oledPitch:
            return AnyShapeStyle(Color.black.opacity(0.97))
        case .minimalClean:
            return AnyShapeStyle(Color.white.opacity(0.9))
        }
    }

    private var pillForeground: Color {
        switch config.theme {
        case .minimalClean:
            return Color.black.opacity(0.82)
        case .frostedGlass:
            return previewSurface == .light ? Color.black.opacity(0.8) : Color.white
        case .albumGlow, .oledPitch:
            return Color.white
        }
    }

    private var previewMenuBarForeground: Color {
        previewSurface == .light ? Color.black.opacity(0.72) : Color.white.opacity(0.88)
    }

    private var previewMenuBarBackground: Color {
        switch previewSurface {
        case .dark: return Color.black.opacity(0.32)
        case .light: return Color.white.opacity(0.55)
        case .wallpaper: return Color.black.opacity(0.2)
        }
    }

    private var previewCaptionColor: Color {
        previewSurface == .light ? Color.black.opacity(0.42) : Color.white.opacity(0.55)
    }

    // MARK: - Trigger & Gesture

    private var triggerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Trigger & Gesture", id: "Pemicu & Gestur"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    SettingsToggleRow(
                        title: lang.t("3-Finger Tap on Menu Bar", id: "Tap 3 Jari di Menu Bar"),
                        subtitle: lang.t(
                            "Default OFF — tap 3 fingers on the menu bar anytime to show or hide.",
                            id: "Bawaan MATI — tap 3 jari di menu bar kapan saja untuk menampilkan atau menyembunyikan."
                        ),
                        isOn: boolBinding(\.enableThreeFingerMenuBarTap)
                    )

                    SettingsDivider()

                    SettingsToggleRow(
                        title: lang.t("Auto-hide when paused", id: "Sembunyi otomatis saat jeda"),
                        subtitle: lang.t(
                            "Fade the pill away whenever playback pauses.",
                            id: "Pudarkan pill setiap kali pemutaran dijeda."
                        ),
                        isOn: boolBinding(\.autoHideWhenPaused)
                    )
                }
            }
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Appearance", id: "Tampilan"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(lang.t("Theme", id: "Tema"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 8),
                                GridItem(.flexible(), spacing: 8)
                            ],
                            spacing: 8
                        ) {
                            ForEach(LyricsBarTheme.allCases) { theme in
                                themeCard(theme)
                            }
                        }
                    }

                    SettingsDivider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text(lang.t("Visualizer", id: "Visualizer"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                        visualizerPicker
                    }

                    SettingsDivider()

                    sliderBlock(
                        title: lang.t("Pill Opacity", id: "Opasitas Pill"),
                        valueText: "\(Int((config.pillOpacity * 100).rounded()))%",
                        value: doubleBinding(\.pillOpacity),
                        range: 0.5...1.0,
                        step: 0.01
                    )

                    SettingsDivider()

                    sliderBlock(
                        title: lang.t("Lyric Size", id: "Ukuran Lirik"),
                        valueText: String(format: "%.1f pt", config.fontSize),
                        value: doubleBinding(\.fontSize),
                        range: 10.5...16.0,
                        step: 0.5
                    )

                    SettingsDivider()

                    VStack(alignment: .leading, spacing: 10) {
                        Text(lang.t("Bar Margins (Live)", id: "Margin Bar (Live)"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 16),
                                GridItem(.flexible(), spacing: 16)
                            ],
                            spacing: 12
                        ) {
                            sliderBlock(
                                title: lang.t("Left Margin", id: "Margin Kiri"),
                                valueText: "\(Int(config.marginLeft.rounded())) pt",
                                value: doubleBinding(\.marginLeft),
                                range: 0...160,
                                step: 2
                            )
                            sliderBlock(
                                title: lang.t("Right Margin", id: "Margin Kanan"),
                                valueText: "\(Int(config.notchTrailingMargin.rounded())) pt",
                                value: doubleBinding(\.notchTrailingMargin),
                                range: 0...160,
                                step: 2
                            )
                            sliderBlock(
                                title: lang.t("Top Margin", id: "Margin Atas"),
                                valueText: "\(Int(config.marginTop.rounded())) pt",
                                value: doubleBinding(\.marginTop),
                                range: 0...12,
                                step: 1
                            )
                            sliderBlock(
                                title: lang.t("Bottom Margin", id: "Margin Bawah"),
                                valueText: "\(Int(config.marginBottom.rounded())) pt",
                                value: doubleBinding(\.marginBottom),
                                range: 0...12,
                                step: 1
                            )
                        }
                    }

                    SettingsDivider()

                    VStack(alignment: .leading, spacing: 14) {
                        SettingsToggleRow(
                            title: lang.t("Bottom Progress Hairline", id: "Garis Progres Bawah"),
                            subtitle: lang.t(
                                "Draw a 1.5pt progress line under the lyrics.",
                                id: "Gambar garis progres 1.5pt di bawah lirik."
                            ),
                            isOn: boolBinding(\.showProgressHairline)
                        )

                        SettingsDivider()

                        SettingsToggleRow(
                            title: lang.t("Show Track Title", id: "Tampilkan Judul Lagu"),
                            subtitle: lang.t(
                                "Keep the current track name on the right edge.",
                                id: "Tetap tampilkan nama lagu di sisi kanan."
                            ),
                            isOn: boolBinding(\.showTrackTitle)
                        )

                        SettingsDivider()

                        SettingsToggleRow(
                            title: lang.t("Instrumental “Up Next” Hint", id: "Petunjuk “Up Next” Instrumental"),
                            subtitle: lang.t(
                                "Show the next line while an instrumental break plays.",
                                id: "Tampilkan baris berikutnya saat bagian instrumental diputar."
                            ),
                            isOn: boolBinding(\.showInstrumentalUpNext)
                        )
                    }
                }
            }
        }
    }

    private func themeCard(_ theme: LyricsBarTheme) -> some View {
        let isSelected = config.theme == theme
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                update { $0.theme = theme }
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                themePreview(theme)
                    .frame(height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
                    )

                Text(theme.title(in: lang))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(theme.caption(in: lang))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? SettingsTheme.accentBlue.opacity(0.12) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(
                        isSelected ? SettingsTheme.accentBlue.opacity(0.6) : Color.primary.opacity(0.08),
                        lineWidth: isSelected ? 1 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(theme.title(in: lang))
    }

    @ViewBuilder
    private func themePreview(_ theme: LyricsBarTheme) -> some View {
        switch theme {
        case .albumGlow:
            LinearGradient(
                colors: [
                    Color(red: 0.40, green: 0.20, blue: 0.66),
                    Color(red: 0.16, green: 0.13, blue: 0.34)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .frostedGlass:
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.55, green: 0.62, blue: 0.78), Color(red: 0.32, green: 0.38, blue: 0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Rectangle().fill(.ultraThinMaterial)
            }
        case .oledPitch:
            Color.black
        case .minimalClean:
            Color.white
        }
    }

    private var visualizerPicker: some View {
        HStack(spacing: 6) {
            ForEach(LyricsVisualizerStyle.allCases) { style in
                let isSelected = config.visualizerStyle == style
                Button {
                    update { $0.visualizerStyle = style }
                } label: {
                    Text(style.title(in: lang))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : Color.primary.opacity(0.82))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? SettingsTheme.accentBlue : Color.primary.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(
                                    isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.09),
                                    lineWidth: 0.75
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(style.title(in: lang))
            }
            Spacer(minLength: 0)
        }
    }

    private func sliderBlock(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            Slider(value: value, in: range, step: step)
                .tint(SettingsTheme.accentBlue)
        }
    }

    // MARK: - Hover & Click-Through

    private var hoverSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Hover & Click-Through", id: "Hover & Click-Through"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(lang.t("When the pointer touches the bar", id: "Saat kursor menyentuh bar"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)

                        hoverModeOption(
                            .cursorSpotlight,
                            title: lang.t("Cursor Spotlight (Default)", id: "Cursor Spotlight (Bawaan)"),
                            caption: lang.t(
                                "Punch a soft transparent hole around the pointer so menus stay usable.",
                                id: "Buat lubang transparan lembut di sekitar kursor agar menu tetap bisa dipakai."
                            )
                        )
                        hoverModeOption(
                            .hideEntireBar,
                            title: lang.t("Hide Entire Bar", id: "Sembunyikan Seluruh Bar"),
                            caption: lang.t(
                                "Fade the whole pill out while the pointer is over it.",
                                id: "Pudarkan seluruh pill selama kursor berada di atasnya."
                            )
                        )
                    }

                    if config.hoverMode == .cursorSpotlight {
                        SettingsDivider()

                        sliderBlock(
                            title: lang.t("Spotlight Radius", id: "Radius Spotlight"),
                            valueText: "\(Int(config.spotlightRadius.rounded())) pt",
                            value: doubleBinding(\.spotlightRadius),
                            range: 32...140,
                            step: 2
                        )
                    }
                }
            }
        }
    }

    private func hoverModeOption(
        _ mode: LyricsHoverMode,
        title: String,
        caption: String
    ) -> some View {
        let isSelected = config.hoverMode == mode
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                update { $0.hoverMode = mode }
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(isSelected ? SettingsTheme.accentBlue : Color.secondary)
                    .padding(.top, 0.5)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(caption)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? SettingsTheme.accentBlue.opacity(0.10) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(
                        isSelected ? SettingsTheme.accentBlue.opacity(0.5) : Color.primary.opacity(0.08),
                        lineWidth: isSelected ? 1 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sources, Language & Cache

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Sources, Language & Cache", id: "Sumber, Bahasa & Cache"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    SettingsToggleRow(
                        title: lang.t("Browser Music Sources", id: "Sumber Musik Browser"),
                        subtitle: lang.t(
                            "YouTube Music, Spotify Web and SoundCloud in Chrome, Arc, Brave and Safari.",
                            id: "YouTube Music, Spotify Web, dan SoundCloud di Chrome, Arc, Brave, dan Safari."
                        ),
                        isOn: boolBinding(\.enableBrowserSources)
                    )

                    SettingsDivider()

                    SettingsToggleRow(
                        title: lang.t("JP / KR / ZH Romanization", id: "Romanisasi JP / KR / ZH"),
                        subtitle: lang.t(
                            "Show romanized lyrics for Japanese, Korean and Chinese songs.",
                            id: "Tampilkan lirik romanisasi untuk lagu Jepang, Korea, dan Mandarin."
                        ),
                        isOn: boolBinding(\.enableRomanization)
                    )

                    SettingsDivider()

                    cacheRow
                }
            }
        }
    }

    private var cacheRow: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "internaldrive")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SettingsTheme.accentBlue)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(SettingsTheme.accentBlue.opacity(0.10))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(lang.t("Offline lyrics cache", id: "Cache lirik offline"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Text(cacheSummary)
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            SettingsPillButton(
                title: lang.t("Clear Cache", id: "Hapus Cache"),
                systemImage: "trash",
                role: .destructive,
                isDisabled: controller.cachedLyricsCount == 0
            ) {
                controller.clearLyricsCache()
            }
        }
    }

    private var cacheSummary: String {
        let count = controller.cachedLyricsCount
        let size = formattedBytes(controller.cachedLyricsBytes)
        return lang.t(
            "\(count) songs · \(size)",
            id: "\(count) lagu · \(size)"
        )
    }

    private func formattedBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: max(0, bytes))
    }
}

// MARK: - Preview Surface

private enum LyricsPreviewSurface: String, CaseIterable, Identifiable {
    case dark
    case light
    case wallpaper

    var id: String { rawValue }

    func title(in lang: AppLanguage) -> String {
        switch self {
        case .dark:      return lang.t("Dark", id: "Gelap")
        case .light:     return lang.t("Light", id: "Terang")
        case .wallpaper: return lang.t("Wallpaper", id: "Wallpaper")
        }
    }
}

// MARK: - Localized Labels

private extension LyricsBarTheme {
    func title(in lang: AppLanguage) -> String {
        switch self {
        case .albumGlow:    return "Album Glow"
        case .frostedGlass: return "Frosted Glass"
        case .oledPitch:    return "OLED Pitch"
        case .minimalClean: return "Minimal Clean"
        }
    }

    func caption(in lang: AppLanguage) -> String {
        switch self {
        case .albumGlow:
            return lang.t("Album-tinted glow", id: "Glow warna album")
        case .frostedGlass:
            return lang.t("Translucent blur", id: "Blur transparan")
        case .oledPitch:
            return lang.t("Deep black", id: "Hitam pekat")
        case .minimalClean:
            return lang.t("Flat & quiet", id: "Datar & tenang")
        }
    }
}

private extension LyricsVisualizerStyle {
    func title(in lang: AppLanguage) -> String {
        switch self {
        case .bars: return lang.t("Bars", id: "Bar")
        case .wave: return lang.t("Wave", id: "Gelombang")
        case .dots: return lang.t("Dots", id: "Titik")
        case .off:  return lang.t("Off", id: "Mati")
        }
    }
}
