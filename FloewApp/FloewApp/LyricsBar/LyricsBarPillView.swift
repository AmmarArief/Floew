import FloewCore
import SwiftUI

/// Bars fill a compact 16pt column on the pill's leading edge.
private struct LyricsBarBarsVisualizer: View {
    let phase: Double
    let color: Color
    let height: CGFloat

    private static let speeds: [Double] = [7.6, 9.4, 6.8, 10.2]
    private static let offsets: [Double] = [0.0, 1.5, 2.9, 0.7]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<4, id: \.self) { index in
                let wave = abs(sin(phase * Self.speeds[index] + Self.offsets[index]))
                Capsule()
                    .fill(color)
                    .frame(width: 2, height: max(2, height * (0.28 + 0.72 * wave)))
            }
        }
        .frame(width: 16, height: height)
    }
}

private struct LyricsBarWaveVisualizer: View {
    let phase: Double
    let color: Color
    let height: CGFloat

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let midY = size.height / 2
            let amplitude = size.height * 0.3
            var x = 0.0
            while x <= Double(size.width) {
                let angle = (x / max(Double(size.width), 1)) * Double.pi * 2 + phase * 6
                let y = midY + CGFloat(sin(angle)) * amplitude
                if x == 0 {
                    path.move(to: CGPoint(x: CGFloat(x), y: y))
                } else {
                    path.addLine(to: CGPoint(x: CGFloat(x), y: y))
                }
                x += 1
            }
            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: 16, height: height)
    }
}

private struct LyricsBarDotsVisualizer: View {
    let phase: Double
    let color: Color
    let height: CGFloat

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                let wave = abs(sin(phase * 6 + Double(index) * 0.9))
                Circle()
                    .fill(color)
                    .frame(width: 3, height: 3)
                    .scaleEffect(0.7 + 0.6 * wave)
                    .opacity(0.45 + 0.55 * wave)
            }
        }
        .frame(width: 16, height: height)
    }
}

/// Three softly pulsing emerald dots used during instrumental breaks.
private struct LyricsBarPulsingDots: View {
    let phase: Double
    let color: Color

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<3, id: \.self) { index in
                let wave = abs(sin(phase * 4.2 + Double(index) * 0.8))
                Circle()
                    .fill(color)
                    .frame(width: 3.5, height: 3.5)
                    .scaleEffect(0.65 + 0.55 * wave)
                    .opacity(0.4 + 0.6 * wave)
            }
        }
        .frame(width: 16, height: 12)
    }
}

/// Inverse radial cutout that makes the pill fully transparent under the pointer,
/// revealing the macOS app menus behind it. Drawn as an alpha mask; the centre of
/// the gradient is removed with `.destinationOut` and fades smoothly to opaque.
private struct LyricsBarSpotlightMask: View {
    let center: CGPoint
    let radius: CGFloat

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            let r = max(1, radius)
            context.blendMode = .destinationOut
            let gradient = Gradient(stops: [
                .init(color: .white, location: 0.0),
                .init(color: .white.opacity(0.85), location: 0.55),
                .init(color: .white.opacity(0.0), location: 1.0)
            ])
            let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
            context.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(gradient, center: center, startRadius: 0, endRadius: r)
            )
        }
    }
}

/// Two aligned copies of the line: a dimmed upcoming layer and a crisp lit layer
/// revealed by a soft horizontal mask that follows `progress`. The whole viewport
/// carries a trailing edge-fade so long lines dissolve instead of hard-clipping.
private struct LyricsBarKaraokeLine: View {
    let text: String
    let progress: Double
    let fontSize: CGFloat
    let litColor: Color
    let dimColor: Color
    let glowColor: Color?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                line(dimColor, glow: false)
                line(litColor, glow: glowColor != nil)
                    .mask(alignment: .leading) {
                        sweepMask(width: geo.size.width)
                    }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .mask(edgeFadeMask)
        }
    }

    private func line(_ color: Color, glow: Bool) -> some View {
        Text(text)
            .font(.system(size: fontSize, weight: .bold, design: .rounded))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .shadow(
                color: glow ? (glowColor ?? .clear).opacity(0.45) : .clear,
                radius: glow ? 5 : 0
            )
    }

    private func sweepMask(width: CGFloat) -> LinearGradient {
        let soft = min(0.12, max(0.02, 20 / max(width, 1)))
        let p = min(max(progress, 0), 1)
        return LinearGradient(
            stops: [
                .init(color: .white, location: max(0, p - soft)),
                .init(color: .white.opacity(0.85), location: p),
                .init(color: .white.opacity(0.0), location: min(1, p + soft))
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var edgeFadeMask: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white, location: 0.0),
                .init(color: .white, location: 0.9),
                .init(color: .white.opacity(0.0), location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

/// Clean, reusable karaoke pill shared by the floating menu bar panel and the
/// Settings Live Preview Studio. Contains no artwork or logo box by design.
struct LyricsBarPillView: View {
    let displayMode: LyricsDisplayMode
    var trackTitle: String? = nil
    var artist: String? = nil
    var trackProgress: Double = 0
    var isPlaying: Bool = false
    var config: LyricsBarConfig = .default
    var cursorLocalPosition: CGPoint? = nil
    var isHovered: Bool = false
    var accentColor: Color = Color(red: 0.42, green: 0.48, blue: 0.98)
    var language: AppLanguage = .default

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let emerald = Color(red: 0.20, green: 0.86, blue: 0.50)

    var body: some View {
        spotlightedPill
            .opacity(config.hoverMode == .hideEntireBar && isHovered ? 0 : 1)
            .animation(.easeOut(duration: 0.16), value: isHovered)
    }

    // MARK: - Hover masking

    @ViewBuilder private var spotlightedPill: some View {
        if config.hoverMode == .cursorSpotlight, let cursor = cursorLocalPosition {
            pillCore
                .mask(
                    LyricsBarSpotlightMask(
                        center: cursor,
                        radius: CGFloat(config.spotlightRadius)
                    )
                )
        } else {
            pillCore
        }
    }

    private var pillCore: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return content
            .padding(.horizontal, 12)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background { themeBackground }
            .overlay { themeBorder }
            .overlay(alignment: .bottom) { progressHairline }
            .clipShape(shape)
            .contentShape(shape)
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        switch displayMode {
        case let .line(text, progress, _, _):
            lineContent(text: text, progress: progress)
        case let .instrumental(upNext):
            instrumentalContent(upNext: upNext)
        case let .trackOnly(title, artist):
            trackOnlyContent(title: title, artist: artist)
        case .idle:
            idleContent
        }
    }

    private func lineContent(text: String, progress: Double) -> some View {
        HStack(spacing: 8) {
            visualizer
            LyricsBarKaraokeLine(
                text: text.isEmpty ? "♪" : text,
                progress: progress,
                fontSize: CGFloat(config.fontSize),
                litColor: litColor,
                dimColor: dimColor,
                glowColor: config.theme == .albumGlow ? accentColor : nil
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: lineHeight)

            if config.showTrackTitle, let trailing = trailingTitle {
                Text(trailing)
                    .font(.system(size: CGFloat(config.fontSize) * 0.82, weight: .medium))
                    .foregroundStyle(secondaryColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 160, alignment: .trailing)
                    .mask(trailingFade)
            }
        }
    }

    private func instrumentalContent(upNext: String?) -> some View {
        HStack(spacing: 8) {
            if isPlaying && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: false)) { timeline in
                    LyricsBarPulsingDots(
                        phase: timeline.date.timeIntervalSinceReferenceDate,
                        color: Self.emerald
                    )
                }
                .frame(width: 16, height: 12)
            } else {
                LyricsBarPulsingDots(phase: 0.6, color: Self.emerald)
                    .frame(width: 16, height: 12)
            }
            Text(instrumentalLabel(upNext: upNext))
                .font(.system(size: CGFloat(config.fontSize) * 0.9, weight: .medium))
                .foregroundStyle(dimColor)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func instrumentalLabel(upNext: String?) -> String {
        guard let upNext, !upNext.isEmpty else {
            return language.t("Instrumental", id: "Instrumental")
        }
        let prefix = language.t("Up next", id: "Berikutnya")
        return "\(prefix): \(upNext)"
    }

    private func trackOnlyContent(title: String, artist: String) -> some View {
        HStack(spacing: 8) {
            visualizer
            HStack(spacing: 0) {
                Text(title)
                    .fontWeight(.semibold)
                    .foregroundStyle(litColor)
                if !artist.isEmpty {
                    Text(" · ").foregroundStyle(dimColor)
                    Text(artist).foregroundStyle(dimColor)
                }
            }
            .font(.system(size: CGFloat(config.fontSize) * 0.92))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var idleContent: some View {
        HStack(spacing: 8) {
            Text(language.t("No music playing", id: "Tidak ada musik"))
                .font(.system(size: CGFloat(config.fontSize) * 0.9, weight: .medium))
                .foregroundStyle(dimColor)
                .lineLimit(1)
        }
    }

    // MARK: - Visualizer

    @ViewBuilder private var visualizer: some View {
        if showsVisualizer {
            TimelineView(
                .animation(
                    minimumInterval: 1.0 / 20.0,
                    paused: !isPlaying || reduceMotion
                )
            ) { timeline in
                let phase = timeline.date.timeIntervalSinceReferenceDate
                switch config.visualizerStyle {
                case .bars:
                    LyricsBarBarsVisualizer(phase: phase, color: accentColor, height: lineHeight)
                case .wave:
                    LyricsBarWaveVisualizer(phase: phase, color: accentColor, height: lineHeight)
                case .dots:
                    LyricsBarDotsVisualizer(phase: phase, color: accentColor, height: lineHeight)
                case .off:
                    EmptyView()
                }
            }
            .frame(width: 16, height: lineHeight)
        }
    }

    private var showsVisualizer: Bool {
        guard config.visualizerStyle != .off else { return false }
        switch displayMode {
        case .line, .trackOnly: return true
        case .instrumental, .idle: return false
        }
    }

    // MARK: - Progress hairline

    @ViewBuilder private var progressHairline: some View {
        if config.showProgressHairline {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(litColor.opacity(0.12))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.85), accentColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(0, geo.size.width * clampedProgress))
                }
            }
            .frame(height: 1.5)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Theming

    @ViewBuilder private var themeBackground: some View {
        switch config.theme {
        case .albumGlow:
            ZStack {
                LinearGradient(
                    colors: [Color(white: 0.13), Color(white: 0.05)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [accentColor.opacity(0.42), .clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: 220
                )
            }
            .opacity(config.pillOpacity)
        case .frostedGlass:
            LinearGradient(
                colors: frostedColors,
                startPoint: .top,
                endPoint: .bottom
            )
            .opacity(config.pillOpacity)
        case .oledPitch:
            Color(white: 0.04)
                .opacity(config.pillOpacity)
        case .minimalClean:
            // Frosted menu-matched backdrop that cleanly hides underlying app
            // menus while staying minimal and borderless; Cursor Spotlight still
            // punches through transparently on hover.
            ZStack {
                Rectangle().fill(.ultraThickMaterial)
                (colorScheme == .dark ? Color.black.opacity(0.28) : Color.white.opacity(0.32))
            }
            .opacity(config.pillOpacity)
        }
    }

    @ViewBuilder private var themeBorder: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        switch config.theme {
        case .albumGlow:
            shape
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.45), location: 0.0),
                            .init(color: .white.opacity(0.06), location: 0.55),
                            .init(color: .white.opacity(0.26), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        case .frostedGlass:
            shape
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                    lineWidth: 0.75
                )
        case .oledPitch:
            shape
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
        case .minimalClean:
            EmptyView()
        }
    }

    private var frostedColors: [Color] {
        colorScheme == .dark
            ? [Color(white: 0.17), Color(white: 0.09)]
            : [Color.white, Color(white: 0.92)]
    }

    private var litColor: Color {
        switch config.theme {
        case .albumGlow, .oledPitch:
            return .white
        case .frostedGlass, .minimalClean:
            return colorScheme == .dark ? .white : Color.black.opacity(0.88)
        }
    }

    private var dimColor: Color { litColor.opacity(0.34) }
    private var secondaryColor: Color { litColor.opacity(0.55) }

    private var trailingFade: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.0), location: 0.0),
                .init(color: .white, location: 0.12),
                .init(color: .white, location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    // MARK: - Geometry

    private var lineHeight: CGFloat {
        CGFloat(config.fontSize) * 1.15
    }

    private var clampedProgress: Double {
        min(max(trackProgress, 0), 1)
    }

    private var trailingTitle: String? {
        guard let title = trackTitle, !title.isEmpty else { return nil }
        guard let artist, !artist.isEmpty else { return title }
        return "\(title) · \(artist)"
    }
}
