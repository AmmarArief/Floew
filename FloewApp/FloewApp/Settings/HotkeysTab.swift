import AppKit
import SwiftUI
import FloewCore

/// Settings → Keyboard shortcuts tab.
/// Groups Fast Launch preset hotkeys and window layout hotkeys into clean
/// Vorssaint-style rounded rows with inline shortcut recording, clear, and reset.
struct HotkeysTab: View {
    @EnvironmentObject var layoutVM: LayoutStoreViewModel
    @EnvironmentObject var workspaceVM: WorkspaceStoreViewModel
    @EnvironmentObject var settingsVM: SettingsStoreViewModel

    private enum RecordingTarget: Equatable {
        case workspace(UUID)
        case layout(UUID)
    }

    @State private var recordingTarget: RecordingTarget?
    @State private var errorMessage: String?

    private var lang: AppLanguage { settingsVM.language }

    var body: some View {
        SettingsScrollPage {
            SettingsCard(padding: 13) {
                Text(lang.t(
                    "Edit every global shortcut configured in Floew on this Mac. Unassigned shortcuts stay inactive until recorded.",
                    id: "Atur semua pintasan global Floew di Mac ini. Pintasan yang kosong tetap nonaktif sampai kamu merekamnya."
                ))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            if !workspaceVM.workspaces.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsSectionHeading(lang.t("Fast Launch Presets", id: "Preset Fast Launch"))

                    VStack(spacing: 8) {
                        ForEach(Workspace.sortedWithPinnedFirst(workspaceVM.workspaces)) { workspace in
                            let isRecording = recordingTarget == .workspace(workspace.id)
                            ShortcutCardRow(
                                title: workspace.name,
                                hotkey: workspace.hotkey,
                                lang: lang,
                                isRecording: isRecording,
                                canReset: defaultWorkspaceHotkey(for: workspace) != workspace.hotkey,
                                leading: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(SettingsTheme.accentBlue.opacity(0.18))
                                            .frame(width: 28, height: 28)
                                        Image(systemName: safeSymbol(workspace.resolvedIconName))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(Color(red: 0.35, green: 0.66, blue: 1.0))
                                    }
                                },
                                onToggleRecord: {
                                    recordingTarget = isRecording ? nil : .workspace(workspace.id)
                                },
                                onCapture: { binding in
                                    assignHotkey(binding, to: workspace)
                                },
                                onClear: {
                                    assignHotkey(nil, to: workspace)
                                },
                                onReset: {
                                    assignHotkey(defaultWorkspaceHotkey(for: workspace), to: workspace)
                                }
                            )
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Window Layouts", id: "Tata Letak Jendela"))

                VStack(spacing: 8) {
                    ForEach(layoutVM.layouts) { layout in
                        let isRecording = recordingTarget == .layout(layout.id)
                        ShortcutCardRow(
                            title: layout.name,
                            hotkey: layout.hotkey,
                            lang: lang,
                            isRecording: isRecording,
                            canReset: defaultLayoutHotkey(for: layout) != layout.hotkey,
                            leading: {
                                LayoutThumbnail(
                                    layout: layout,
                                    size: CGSize(width: 28, height: 19),
                                    tint: SettingsTheme.accentBlue.opacity(0.9)
                                )
                            },
                            onToggleRecord: {
                                recordingTarget = isRecording ? nil : .layout(layout.id)
                            },
                            onCapture: { binding in
                                assignHotkey(binding, to: layout)
                            },
                            onClear: {
                                assignHotkey(nil, to: layout)
                            },
                            onReset: {
                                assignHotkey(defaultLayoutHotkey(for: layout), to: layout)
                            }
                        )
                    }
                }
            }
        }
        .alert(lang.t("Shortcut Conflict", id: "Pintasan Bentrok"), isPresented: .constant(errorMessage != nil)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func safeSymbol(_ name: String) -> String {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil ? name : "bolt.fill"
    }

    private func defaultLayoutHotkey(for layout: CustomLayout) -> HotkeyBinding? {
        PresetSeeds.all.first(where: { $0.id == layout.id })?.hotkey
    }

    private func defaultWorkspaceHotkey(for workspace: Workspace) -> HotkeyBinding? {
        WorkspaceSeeds.all.first(where: { $0.id == workspace.id })?.hotkey
    }

    private func assignHotkey(_ binding: HotkeyBinding?, to layout: CustomLayout) {
        var copy = layout
        copy.hotkey = binding
        do {
            try layoutVM.store.update(copy)
            recordingTarget = nil
        } catch let LayoutStoreError.hotkeyConflict(existingResource) {
            errorMessage = lang.t(
                "That shortcut is already assigned to \"\(existingResource)\".",
                id: "Pintasan itu sudah dipakai oleh \"\(existingResource)\"."
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func assignHotkey(_ binding: HotkeyBinding?, to workspace: Workspace) {
        var copy = workspace
        copy.hotkey = binding
        do {
            try workspaceVM.update(copy)
            recordingTarget = nil
        } catch let WorkspaceStoreError.hotkeyConflict(existingResource) {
            errorMessage = lang.t(
                "That shortcut is already assigned to \"\(existingResource)\".",
                id: "Pintasan itu sudah dipakai oleh \"\(existingResource)\"."
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ShortcutCardRow<Leading: View>: View {
    let title: String
    let hotkey: HotkeyBinding?
    let lang: AppLanguage
    let isRecording: Bool
    let canReset: Bool
    @ViewBuilder var leading: () -> Leading
    let onToggleRecord: () -> Void
    let onCapture: (HotkeyBinding) -> Void
    let onClear: () -> Void
    let onReset: () -> Void

    @State private var hoveringPill = false

    var body: some View {
        SettingsCard(padding: 12) {
            HStack(spacing: 12) {
                leading()

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(hotkey != nil ? Color.green.opacity(0.9) : Color.secondary.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text(hotkey != nil ? lang.t("Active", id: "Aktif") : lang.t("Inactive", id: "Nonaktif"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                if isRecording {
                    HotkeyCaptureView { binding in
                        onCapture(binding)
                    }
                    .frame(width: 128, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(SettingsTheme.accentBlue, lineWidth: 1.5)
                    )
                } else {
                    Button(action: onToggleRecord) {
                        Text(hotkey?.displayString ?? lang.t("Record shortcut", id: "Rekam pintasan"))
                            .font(.system(size: 12, weight: hotkey != nil ? .semibold : .medium))
                            .foregroundStyle(hotkey != nil ? .primary : .secondary)
                            .frame(minWidth: 108)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(hoveringPill ? Color.primary.opacity(0.14) : Color.primary.opacity(0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Color.primary.opacity(0.1), lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveringPill = $0 }
                    .help(lang.t("Click to record a new shortcut", id: "Klik untuk merekam pintasan baru"))
                }

                if hotkey != nil || isRecording {
                    Button(action: isRecording ? onToggleRecord : onClear) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.primary.opacity(0.09)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(isRecording ? lang.t("Cancel recording", id: "Batalkan rekaman") : lang.t("Clear shortcut", id: "Hapus pintasan"))
                }

                SettingsPillButton(title: lang.t("Reset", id: "Reset"), isDisabled: !canReset) {
                    onReset()
                }
            }
        }
    }
}
