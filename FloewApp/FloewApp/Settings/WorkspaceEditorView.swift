import AppKit
import SwiftUI
import FloewCore

/// Workspace editor — basics (name / layout / hotkey), apps (launch / quit),
/// focus (Shortcut names), and triggers. Changes auto-save to `WorkspaceStore`
/// immediately for discrete controls (icon, pin, layout, hotkey, apps, triggers)
/// and after a short 250 ms coalesce for free-text typing (flushed on Return
/// and view disappear).
///
/// Interpolated error messages use `String(format: String(localized:), arg)`
/// per Cross-cutting §1 — the catalog key carries a `%@` placeholder.
struct WorkspaceEditorView: View {
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @EnvironmentObject var coordinator: Coordinator
    let workspace: Workspace
    @State private var draft: Workspace
    /// Last-committed snapshot in `WorkspaceStore`. Used to classify edit
    /// cadence and ignore redundant echoes when the store republishes.
    @State private var savedBaseline: Workspace
    @State private var debounceTask: Task<Void, Never>?
    @State private var savedBadgeTask: Task<Void, Never>?
    let originalID: UUID
    @ObservedObject var workspaceStore: WorkspaceStoreViewModel
    @ObservedObject var layoutStore: LayoutStoreViewModel
    let calendarPermissionRequester: () async -> Bool
    @Binding var saveStatus: SettingsAutoSaveStatus
    @State private var saveError: String?

    private var lang: AppLanguage { settingsVM.language }

    init(
        workspace: Workspace,
        workspaceStore: WorkspaceStoreViewModel,
        layoutStore: LayoutStoreViewModel,
        calendarPermissionRequester: @escaping () async -> Bool = { true },
        saveStatus: Binding<SettingsAutoSaveStatus> = .constant(.idle)
    ) {
        self.workspace = workspace
        self._draft = State(initialValue: workspace)
        self._savedBaseline = State(initialValue: workspace)
        self.originalID = workspace.id
        self.workspaceStore = workspaceStore
        self.layoutStore = layoutStore
        self.calendarPermissionRequester = calendarPermissionRequester
        self._saveStatus = saveStatus
    }

    var body: some View {
        SettingsScrollPage {
            // MARK: Basics
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Basics", id: "Dasar"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Text(lang.t("Name", id: "Nama"))
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 110, alignment: .leading)
                            TextField(lang.t("Name", id: "Nama"), text: $draft.name)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(flushPendingSave)
                        }

                        SettingsDivider()

                        SettingsToggleRow(
                            title: lang.t("Pin to top of Fast Launch", id: "Sematkan di paling atas Fast Launch"),
                            isOn: $draft.isPinned
                        )

                        SettingsDivider()

                        PresetIconPicker(
                            selectedIcon: $draft.iconName,
                            fallbackIcon: draft.resolvedIconName,
                            language: lang
                        )

                        SettingsDivider()

                        HotkeyField(chord: $draft.hotkey, lang: lang)

                        Text(lang.t(
                            "Press once to launch & restore windows; press again while active to save positions & close apps.",
                            id: "Tekan sekali untuk buka & pulihkan jendela; tekan lagi saat aktif untuk simpan posisi & tutup aplikasi."
                        ))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                        if let err = saveError {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                Text(err)
                                    .font(.caption)
                            }
                            .foregroundStyle(.red)
                        }
                    }
                }
            }

            // MARK: Window Placement Memory
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Window placement memory", id: "Ingat posisi window"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        SettingsToggleRow(
                            title: lang.t(
                                "Remember last window positions",
                                id: "Ingat posisi window terakhir"
                            ),
                            subtitle: lang.t(
                                "Saves each app's window position, size, and display when closed or stopped, and restores them on Fast Launch.",
                                id: "Menyimpan posisi, ukuran, dan layar tiap aplikasi saat ditutup atau dihentikan, lalu memulihkannya saat Fast Launch."
                            ),
                            isOn: $draft.rememberWindowPositions
                        )

                        if draft.rememberWindowPositions || !draft.savedWindowPositions.isEmpty {
                            SettingsDivider()

                            HStack(spacing: 8) {
                                savedWindowPositionsPill
                                Spacer(minLength: 8)
                                SettingsPillButton(
                                    title: lang.t("Capture now", id: "Simpan sekarang"),
                                    systemImage: "camera.viewfinder",
                                    action: captureWindowPositionsNow
                                )
                                SettingsPillButton(
                                    title: lang.t("Clear saved", id: "Hapus tersimpan"),
                                    systemImage: "trash",
                                    role: .destructive,
                                    isDisabled: draft.savedWindowPositions.isEmpty,
                                    action: clearSavedWindowPositions
                                )
                            }

                            Text(lang.t(
                                "Restores position, size, and display. macOS does not let apps assign windows to Mission Control Spaces.",
                                id: "Memulihkan posisi, ukuran, dan layar. macOS tidak mengizinkan aplikasi menetapkan window ke Space Mission Control."
                            ))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            // MARK: Layout & Displays
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Layout & Displays", id: "Tata Letak & Layar"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        LayoutPickerView(
                            selectedID: $draft.layoutID,
                            layoutStore: layoutStore
                        )

                        if draft.rememberWindowPositions {
                            Text(lang.t(
                                "Used as fallback when no saved window positions exist for this preset.",
                                id: "Dipakai sebagai cadangan saat belum ada posisi jendela tersimpan untuk preset ini."
                            ))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        SettingsDivider()

                        DisplayLayoutsEditor(
                            displayLayouts: $draft.displayLayouts,
                            fallbackLayoutID: draft.layoutID,
                            layoutStore: layoutStore
                        )
                    }
                }
            }

            // MARK: Apps
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Apps", id: "Aplikasi"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        AppPickerView(bundleIDs: $draft.appsToLaunch, label: "workspace.editor.apps_to_launch")
                        SettingsDivider()
                        AppPickerView(bundleIDs: $draft.appsToQuit, label: "workspace.editor.apps_to_quit")
                    }
                }
            }

            // MARK: Persistent Workspace
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Persistent Workspace", id: "Ruang Kerja Persisten"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        AppPickerView(bundleIDs: $draft.pinnedApps, label: "workspace.editor.pinned_apps")

                        SettingsDivider()

                        SettingsToggleRow(
                            title: lang.t("Assign to a Desktop", id: "Tetapkan ke Desktop"),
                            subtitle: lang.t(
                                "Switches to this Mission Control Desktop when launching the preset.",
                                id: "Berpindah ke Desktop Mission Control ini saat preset dijalankan."
                            ),
                            isOn: isDesktopAssigned
                        )

                        if draft.assignedDesktop != nil {
                            HStack(spacing: 12) {
                                Text("\(lang.t("Desktop", id: "Desktop")) \(draft.assignedDesktop ?? 1)")
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Stepper("", value: desktopNumber, in: 1...9)
                                    .labelsHidden()
                            }
                        }

                        SettingsDivider()

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 12) {
                                Text(lang.t("Other apps", id: "Aplikasi lain"))
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Picker("", selection: $draft.enforcementMode) {
                                    ForEach(WorkspaceEnforcementMode.allCases, id: \.self) { mode in
                                        Text(enforcementTitle(for: mode)).tag(mode)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 260)
                            }
                            Text(enforcementDescription(for: draft.enforcementMode))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            // MARK: Focus
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Focus", id: "Mode Fokus"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Text(lang.t("Shortcut on activate", id: "Shortcut saat aktif"))
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 150, alignment: .leading)
                            TextField(
                                lang.t("Shortcut on activate", id: "Shortcut saat aktif"),
                                text: .init(
                                    get: { draft.focusMode?.shortcutNameOn ?? "" },
                                    set: { newValue in
                                        var f = draft.focusMode ?? FocusModeReference()
                                        f.shortcutNameOn = newValue.isEmpty ? nil : newValue
                                        draft.focusMode = (f.shortcutNameOn == nil && f.shortcutNameOff == nil) ? nil : f
                                    }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(flushPendingSave)
                        }

                        SettingsDivider()

                        HStack(spacing: 12) {
                            Text(lang.t("Shortcut on leave", id: "Shortcut saat keluar"))
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 150, alignment: .leading)
                            TextField(
                                lang.t("Shortcut on leave", id: "Shortcut saat keluar"),
                                text: .init(
                                    get: { draft.focusMode?.shortcutNameOff ?? "" },
                                    set: { newValue in
                                        var f = draft.focusMode ?? FocusModeReference()
                                        f.shortcutNameOff = newValue.isEmpty ? nil : newValue
                                        draft.focusMode = (f.shortcutNameOn == nil && f.shortcutNameOff == nil) ? nil : f
                                    }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(flushPendingSave)
                        }

                        Text(lang.t(
                            "Optional Apple Shortcuts names to toggle Focus Mode.",
                            id: "Nama Apple Shortcuts opsional untuk menyalakan atau mematikan Mode Fokus."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    }
                }
            }

            // MARK: Triggers
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Triggers", id: "Pemicu Otomatis"))

                SettingsCard {
                    WorkspaceTriggerEditor(
                        triggers: $draft.triggers,
                        calendarPermissionRequester: calendarPermissionRequester
                    )
                }
            }
        }
        .onChange(of: draft) { _, newValue in
            handleDraftChange(newValue)
        }
        .onChange(of: workspace) { _, external in
            syncExternalUpdate(external)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            flushPendingSave()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            flushPendingSave()
        }
        .onDisappear {
            debounceTask?.cancel()
            debounceTask = nil
            savedBadgeTask?.cancel()
            savedBadgeTask = nil
            if draft != savedBaseline,
               workspaceStore.store.workspaces.contains(where: { $0.id == originalID }) {
                try? workspaceStore.update(draft)
            }
        }
    }

    private var isDesktopAssigned: Binding<Bool> {
        Binding(
            get: { draft.assignedDesktop != nil },
            set: { enabled in
                draft.assignedDesktop = enabled ? (draft.assignedDesktop ?? 1) : nil
            }
        )
    }

    private var desktopNumber: Binding<Int> {
        Binding(
            get: { draft.assignedDesktop ?? 1 },
            set: { draft.assignedDesktop = min(max($0, 1), 9) }
        )
    }

    /// Count pill: how many window snapshots Fast Launch will restore.
    private var savedWindowPositionsPill: some View {
        let count = draft.savedWindowPositions.count
        let hasSaved = count > 0
        // Green only when Fast Launch will actually restore these snapshots;
        // stored-but-ignored looks calm instead of falsely ready.
        let willRestore = hasSaved && draft.rememberWindowPositions
        let label: String
        if count == 0 {
            label = lang.t("No positions saved yet", id: "Belum ada posisi tersimpan")
        } else if count == 1 {
            label = lang.t("1 window saved", id: "1 window tersimpan")
        } else {
            label = String(
                format: lang.t("%d windows saved", id: "%d window tersimpan"),
                count
            )
        }

        return HStack(spacing: 6) {
            Image(systemName: willRestore ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(willRestore ? Color(red: 0.22, green: 0.78, blue: 0.44) : Color.secondary)
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(willRestore ? Color.primary.opacity(0.88) : Color.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(willRestore ? Color.green.opacity(0.12) : Color.primary.opacity(0.06))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    willRestore ? Color.green.opacity(0.24) : Color.primary.opacity(0.08),
                    lineWidth: 0.75
                )
        )
        .animation(.easeInOut(duration: 0.15), value: willRestore)
    }

    private func captureWindowPositionsNow() {
        let id = draft.id
        coordinator.captureWorkspaceWindowPositions(id: id)
        guard let refreshed = workspaceStore.store.workspaces.first(where: { $0.id == id }) else { return }
        // Mirror baseline first so `handleDraftChange` sees no diff and cannot
        // write the pre-capture snapshot back over the fresh one.
        savedBaseline.rememberWindowPositions = refreshed.rememberWindowPositions
        savedBaseline.savedWindowPositions = refreshed.savedWindowPositions
        draft.rememberWindowPositions = refreshed.rememberWindowPositions
        draft.savedWindowPositions = refreshed.savedWindowPositions
    }

    private func clearSavedWindowPositions() {
        guard !draft.savedWindowPositions.isEmpty else { return }
        coordinator.clearSavedWindowPositions(id: draft.id)
        savedBaseline.savedWindowPositions = []
        draft.savedWindowPositions = []
    }

    private func handleDraftChange(_ newValue: Workspace) {
        switch newValue.autoSaveMode(comparedTo: savedBaseline) {
        case .none:
            debounceTask?.cancel()
            debounceTask = nil
            if saveStatus == .saving {
                saveStatus = .idle
            }
        case .immediate:
            debounceTask?.cancel()
            debounceTask = nil
            commitSave(newValue)
        case .debounced:
            saveStatus = .saving
            debounceTask?.cancel()
            debounceTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                commitSave(draft)
            }
        }
    }

    private func flushPendingSave() {
        debounceTask?.cancel()
        debounceTask = nil
        commitSave(draft)
    }

    private func syncExternalUpdate(_ external: Workspace) {
        guard external != savedBaseline else { return }
        if draft == savedBaseline {
            savedBaseline = external
            draft = external
        } else {
            // Preserve active text typing while mirroring out-of-band updates
            // (menu-bar pin toggles, auto-captured window snapshots, Capture/Clear).
            if external.isPinned != savedBaseline.isPinned {
                savedBaseline.isPinned = external.isPinned
                draft.isPinned = external.isPinned
            }
            if external.savedWindowPositions != savedBaseline.savedWindowPositions {
                savedBaseline.savedWindowPositions = external.savedWindowPositions
                draft.savedWindowPositions = external.savedWindowPositions
            }
            if external.rememberWindowPositions != savedBaseline.rememberWindowPositions {
                savedBaseline.rememberWindowPositions = external.rememberWindowPositions
                draft.rememberWindowPositions = external.rememberWindowPositions
            }
        }
    }

    private func commitSave(_ candidate: Workspace) {
        guard candidate != savedBaseline else {
            if saveStatus == .saving { saveStatus = .idle }
            return
        }
        do {
            try workspaceStore.update(candidate)
            let persisted = workspaceStore.store.workspaces.first(where: { $0.id == originalID }) ?? candidate
            saveError = nil
            savedBaseline = persisted
            if draft != persisted {
                draft = persisted
            }
            saveStatus = .saved
            savedBadgeTask?.cancel()
            savedBadgeTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1800))
                guard !Task.isCancelled else { return }
                if saveStatus == .saved {
                    saveStatus = .idle
                }
            }
        } catch WorkspaceStoreError.hotkeyConflict(let resource) {
            let message = String(format: String(localized: "workspace.editor.error.hotkey_conflict"), resource)
            saveError = message
            saveStatus = .error(message)
            // Revert only the conflicting shortcut so other edits stay valid and keep auto-saving.
            if draft.hotkey != savedBaseline.hotkey {
                draft.hotkey = savedBaseline.hotkey
            }
        } catch WorkspaceStoreError.notFound(let id) {
            if workspaceStore.store.workspaces.contains(where: { $0.id == originalID }) {
                let message = String(format: String(localized: "workspace.editor.error.not_found"), id.uuidString)
                saveError = message
                saveStatus = .error(message)
            }
        } catch {
            saveError = error.localizedDescription
            saveStatus = .error(error.localizedDescription)
        }
    }

    private func enforcementTitle(for mode: WorkspaceEnforcementMode) -> String {
        switch mode {
        case .off:
            return lang.t("Off", id: "Mati")
        case .arrangeOnly:
            return lang.t("Arrange only", id: "Tata saja")
        case .hideWhenInactive:
            return lang.t("Hide inactive", id: "Sembunyikan yang tidak aktif")
        case .quitWhenInactive:
            return lang.t("Quit inactive", id: "Tutup yang tidak aktif")
        }
    }

    private func enforcementDescription(for mode: WorkspaceEnforcementMode) -> String {
        switch mode {
        case .off:
            return lang.t("Leave other open apps untouched.", id: "Biarkan aplikasi lain yang terbuka apa adanya.")
        case .arrangeOnly:
            return lang.t("Launch and arrange this preset's apps without hiding others.", id: "Buka dan rapikan aplikasi preset ini tanpa menyembunyikan aplikasi lain.")
        case .hideWhenInactive:
            return lang.t("Hide apps belonging to other presets while this one is active.", id: "Sembunyikan aplikasi milik preset lain saat preset ini aktif.")
        case .quitWhenInactive:
            return lang.t("Ask apps belonging to other presets to quit when switching.", id: "Minta aplikasi milik preset lain untuk keluar saat berpindah preset.")
        }
    }
}

/// Compact chord-capture field used inside the Workspace editor. Wraps the
/// existing V0.2 `HotkeyCaptureView` (which uses a callback-style NSView) and
/// adapts it to a `@Binding var chord: HotkeyBinding?` surface.
private struct HotkeyField: View {
    @Binding var chord: HotkeyBinding?
    var lang: AppLanguage = .english
    @State private var recording: Bool = false

    var body: some View {
        HStack {
            Text(lang.t("Shortcut", id: "Pintasan")).frame(width: 120, alignment: .leading)
            if recording {
                HotkeyCaptureView { binding in
                    chord = binding
                    recording = false
                }
                .frame(height: 24)
            } else {
                Text(chord?.displayString ?? lang.t("None", id: "Tidak ada"))
                    .frame(minWidth: 80, alignment: .leading)
                    .foregroundStyle(chord == nil ? .secondary : .primary)
            }
            Spacer()
            Button(recording ? lang.t("Cancel", id: "Batal") : lang.t("Record", id: "Rekam")) {
                recording.toggle()
            }
            Button(lang.t("Clear", id: "Hapus")) {
                chord = nil
                recording = false
            }
            .disabled(chord == nil)
        }
    }
}
