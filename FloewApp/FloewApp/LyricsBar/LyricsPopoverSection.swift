import FloewCore
import Foundation
import SwiftUI

/// Compact Now Playing + Lyrics Bar control card for Floew's menu bar popover.
/// Shows the source, a one-tap bar toggle, the live lyric line and transport
/// controls with a small sync-offset stepper.
struct LyricsPopoverSection<Controller: LyricsBarManaging>: View {
    @ObservedObject var controller: Controller
    var language: AppLanguage = .english

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveringTransport: TransportButton?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            topRow
            trackRow
            lyricPreview
            controlsRow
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

    // MARK: - Top Row

    private var topRow: some View {
        HStack(spacing: 8) {
            sourceBadge

            if controller.isFetchingLyrics {
                HStack(spacing: 4) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(language.t("Fetching", id: "Mengambil"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .transition(.opacity)
            }

            Spacer(minLength: 6)

            visibilityButton
        }
    }

    private var sourceBadge: some View {
        let source = controller.currentTrack?.source
        return HStack(spacing: 5) {
            Image(systemName: sourceSymbol(source))
                .font(.system(size: 10, weight: .semibold))
            Text(source?.displayName ?? language.t("Idle", id: "Diam"))
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(sourceTint(source))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(sourceTint(source).opacity(0.13)))
        .overlay(Capsule().stroke(sourceTint(source).opacity(0.26), lineWidth: 0.75))
    }

    private func sourceSymbol(_ source: MediaSourceKind?) -> String {
        switch source {
        case .spotify:                return "music.note"
        case .appleMusic:             return "apple.logo"
        case .browserYouTubeMusic:    return "play.rectangle.fill"
        case .browserSpotifyWeb:      return "globe"
        case .browserSoundCloud:      return "cloud.fill"
        case .unknown:                return "music.note"
        case nil:                     return "moon.zzz.fill"
        }
    }

    private func sourceTint(_ source: MediaSourceKind?) -> Color {
        switch source {
        case .spotify, .browserSpotifyWeb: return LyricsPopoverUI.spotify
        case .appleMusic:                  return LyricsPopoverUI.appleMusic
        case .browserYouTubeMusic:         return LyricsPopoverUI.youtube
        case .browserSoundCloud:           return LyricsPopoverUI.soundCloud
        case .unknown:                     return SettingsTheme.accentBlue
        case nil:                          return .secondary
        }
    }

    private var visibilityButton: some View {
        let isOn = controller.isVisible
        return Button {
            controller.toggleVisibility()
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(isOn ? Color.white : Color.secondary.opacity(0.7))
                    .frame(width: 5, height: 5)
                Text(
                    isOn
                        ? language.t("Lyrics Bar: ON", id: "Lyrics Bar: AKTIF")
                        : language.t("Lyrics Bar: OFF", id: "Lyrics Bar: MATI")
                )
                .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(isOn ? .white : Color.primary.opacity(0.82))
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(isOn ? SettingsTheme.accentBlue : Color.primary.opacity(0.08))
            )
            .overlay(
                Capsule()
                    .stroke(isOn ? Color.white.opacity(0.18) : Color.primary.opacity(0.1), lineWidth: 0.75)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(
            isOn
                ? language.t("Hide the Lyrics Bar", id: "Sembunyikan Lyrics Bar")
                : language.t("Show the Lyrics Bar", id: "Tampilkan Lyrics Bar")
        )
    }

    // MARK: - Track Row

    private var trackRow: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(trackTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(trackArtist)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 6)

            if let provider = controller.currentDocument?.provider, provider != .none {
                Text(provider.displayName)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    .overlay(Capsule().stroke(Color.primary.opacity(0.09), lineWidth: 0.75))
            }
        }
    }

    private var trackTitle: String {
        guard let track = controller.currentTrack else {
            return language.t("Nothing playing", id: "Tidak ada yang diputar")
        }
        return track.title
    }

    private var trackArtist: String {
        guard let track = controller.currentTrack else {
            return language.t("Start music to see lyrics", id: "Putar musik untuk melihat lirik")
        }
        return track.artist
    }

    // MARK: - Lyric Preview

    private var lyricPreview: some View {
        HStack(spacing: 8) {
            Image(systemName: "quote.bubble.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(SettingsTheme.accentBlue.opacity(0.85))

            Text(lyricPreviewText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(lyricPreviewColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }

    private var lyricPreviewText: String {
        switch controller.displayMode {
        case .line(let text, _, _, _):
            return text.isEmpty
                ? language.t("♪ Instrumental", id: "♪ Instrumental")
                : text
        case .instrumental(let upNext):
            if let upNext, !upNext.isEmpty {
                return "•••  \(upNext)"
            }
            return language.t("••• Instrumental", id: "••• Instrumental")
        case .trackOnly:
            return language.t("No synced lyrics found", id: "Lirik tersinkron tidak ditemukan")
        case .idle:
            return language.t("Lyrics appear here while music plays", id: "Lirik muncul di sini saat musik diputar")
        }
    }

    private var lyricPreviewColor: Color {
        switch controller.displayMode {
        case .line:
            return .primary
        case .instrumental, .trackOnly, .idle:
            return .secondary
        }
    }

    // MARK: - Controls

    private var controlsRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                transportButton(.previous, symbol: "backward.fill") {
                    controller.previousTrack()
                }
                transportButton(
                    .playPause,
                    symbol: controller.currentTrack?.isPlaying == true ? "pause.fill" : "play.fill",
                    prominent: true
                ) {
                    controller.playPause()
                }
                transportButton(.next, symbol: "forward.fill") {
                    controller.nextTrack()
                }
            }
            .disabled(controller.currentTrack == nil)
            .opacity(controller.currentTrack == nil ? 0.45 : 1)

            Spacer(minLength: 8)

            offsetStepper
        }
    }

    private enum TransportButton {
        case previous
        case playPause
        case next
    }

    private func transportButton(
        _ kind: TransportButton,
        symbol: String,
        prominent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveringTransport == kind
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 10.5 : 9.5, weight: .semibold))
                .foregroundStyle(prominent ? Color.white : Color.primary.opacity(0.85))
                .frame(width: prominent ? 26 : 23, height: prominent ? 26 : 23)
                .background(
                    Circle()
                        .fill(
                            prominent
                                ? SettingsTheme.accentBlue.opacity(isHovered ? 1 : 0.9)
                                : Color.primary.opacity(isHovered ? 0.14 : 0.08)
                        )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(transportAccessibilityLabel(for: kind))
        .help(transportAccessibilityLabel(for: kind))
        .onHover { hovering in
            hoveringTransport = hovering ? kind : (hoveringTransport == kind ? nil : hoveringTransport)
        }
    }

    private func transportAccessibilityLabel(for kind: TransportButton) -> String {
        switch kind {
        case .previous:
            return language.t("Previous track", id: "Lagu sebelumnya")
        case .playPause:
            return (controller.currentTrack?.isPlaying ?? false)
                ? language.t("Pause", id: "Jeda")
                : language.t("Play", id: "Putar")
        case .next:
            return language.t("Next track", id: "Lagu berikutnya")
        }
    }

    private var offsetStepper: some View {
        HStack(spacing: 0) {
            offsetButton(title: "-0.2s") {
                controller.adjustTimingOffset(by: -0.2)
            }

            Divider()
                .frame(height: 14)
                .opacity(0.4)

            Button {
                controller.resetTimingOffset()
            } label: {
                Text(langOffsetLabel)
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .frame(minWidth: 58)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(language.t("Reset sync offset", id: "Atur ulang offset sinkron"))

            Divider()
                .frame(height: 14)
                .opacity(0.4)

            offsetButton(title: "+0.2s") {
                controller.adjustTimingOffset(by: 0.2)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
        .fixedSize()
    }

    private func offsetButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(language.t("Adjust lyric sync \(title)", id: "Geser sinkron lirik \(title)"))
        .help(language.t("Adjust lyric sync \(title)", id: "Geser sinkron lirik \(title)"))
    }

    private var langOffsetLabel: String {
        let offset = controller.timingOffsetSeconds
        let value = abs(offset) < 0.05 ? "0.0s" : String(format: "%+.1fs", offset)
        return language.t("Sync", id: "Sinkron") + " " + value
    }
}

private enum LyricsPopoverUI {
    static let spotify = Color(red: 0.11, green: 0.73, blue: 0.33)
    static let appleMusic = Color(red: 0.98, green: 0.24, blue: 0.42)
    static let youtube = Color(red: 0.93, green: 0.13, blue: 0.13)
    static let soundCloud = Color(red: 0.98, green: 0.42, blue: 0.09)
}
