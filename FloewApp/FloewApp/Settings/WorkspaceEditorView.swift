import AppKit
import SwiftUI
import FloewCore

/// Live persistence indicator shared between `WorkspaceEditorView` and the
/// pinned header strip in `WorkspacesTab`.
enum WorkspaceAutoSaveStatus: Equatable {
    case idle
    case saving
    case saved
    case error(String)
}

/// Workspace editor — basics (name / layout / hotkey), apps (launch / quit),
/// focus (Shortcut names), and triggers. Changes auto-save to `WorkspaceStore`
/// immediately for discrete controls (icon, pin, layout, hotkey, apps, triggers)
/// and after a short 250 ms coalesce for free-text typing (flushed on Return
/// and view disappear).
///
/// Interpolated error messages use `String(format: String(localized:), arg)`
/// per Cross-cutting §1 — the catalog key carries a `%@` placeholder.
struct WorkspaceEditorView: View {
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
    @Binding var saveStatus: WorkspaceAutoSaveStatus
    @State private var saveError: String?

    init(
        workspace: Workspace,
        workspaceStore: WorkspaceStoreViewModel,
        layoutStore: LayoutStoreViewModel,
        calendarPermissionRequester: @escaping () async -> Bool = { true },
        saveStatus: Binding<WorkspaceAutoSaveStatus> = .constant(.idle)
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
        Form {
            Section("workspace.editor.section.basics") {
                TextField("workspace.editor.name", text: $draft.name)
                    .onSubmit(flushPendingSave)
                Toggle("Pin to top of Fast Launch", isOn: $draft.isPinned)
                PresetIconPicker(
                    selectedIcon: $draft.iconName,
                    fallbackIcon: draft.resolvedIconName
                )
                LayoutPickerView(
                    selectedID: $draft.layoutID,
                    layoutStore: layoutStore
                )
                HotkeyField(chord: $draft.hotkey)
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
            Section("workspace.editor.section.displays") {
                DisplayLayoutsEditor(
                    displayLayouts: $draft.displayLayouts,
                    fallbackLayoutID: draft.layoutID,
                    layoutStore: layoutStore
                )
            }
            Section("workspace.editor.section.apps") {
                AppPickerView(bundleIDs: $draft.appsToLaunch, label: "workspace.editor.apps_to_launch")
                AppPickerView(bundleIDs: $draft.appsToQuit,   label: "workspace.editor.apps_to_quit")
            }
            Section("workspace.editor.section.persistent") {
                AppPickerView(bundleIDs: $draft.pinnedApps, label: "workspace.editor.pinned_apps")
                Toggle("workspace.editor.desktop.assign", isOn: isDesktopAssigned)
                if draft.assignedDesktop != nil {
                    Stepper(value: desktopNumber, in: 1...9) {
                        Text(String(
                            format: String(localized: "workspace.editor.desktop.number"),
                            draft.assignedDesktop ?? 1
                        ))
                    }
                }
                Text("workspace.editor.desktop.hint")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("workspace.editor.enforcement", selection: $draft.enforcementMode) {
                    ForEach(WorkspaceEnforcementMode.allCases, id: \.self) { mode in
                        Text(enforcementTitle(for: mode)).tag(mode)
                    }
                }
                Text(enforcementDescription(for: draft.enforcementMode))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("workspace.editor.section.focus") {
                TextField(
                    "workspace.editor.focus.shortcut_on",
                    text: .init(
                        get: { draft.focusMode?.shortcutNameOn ?? "" },
                        set: { newValue in
                            var f = draft.focusMode ?? FocusModeReference()
                            f.shortcutNameOn = newValue.isEmpty ? nil : newValue
                            draft.focusMode = (f.shortcutNameOn == nil && f.shortcutNameOff == nil) ? nil : f
                        }
                    )
                )
                .onSubmit(flushPendingSave)
                TextField(
                    "workspace.editor.focus.shortcut_off",
                    text: .init(
                        get: { draft.focusMode?.shortcutNameOff ?? "" },
                        set: { newValue in
                            var f = draft.focusMode ?? FocusModeReference()
                            f.shortcutNameOff = newValue.isEmpty ? nil : newValue
                            draft.focusMode = (f.shortcutNameOn == nil && f.shortcutNameOff == nil) ? nil : f
                        }
                    )
                )
                .onSubmit(flushPendingSave)
                Text("workspace.editor.focus.hint").font(.caption).foregroundStyle(.secondary)
            }
            Section("workspace.editor.section.triggers") {
                WorkspaceTriggerEditor(
                    triggers: $draft.triggers,
                    calendarPermissionRequester: calendarPermissionRequester
                )
            }
        }
        .formStyle(.grouped)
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
        } else if external.isPinned != savedBaseline.isPinned {
            // Preserve active text typing while mirroring menu-bar pin toggles.
            savedBaseline.isPinned = external.isPinned
            draft.isPinned = external.isPinned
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

    private func enforcementTitle(for mode: WorkspaceEnforcementMode) -> LocalizedStringKey {
        switch mode {
        case .off:
            return "workspace.editor.enforcement.off"
        case .arrangeOnly:
            return "workspace.editor.enforcement.arrange_only"
        case .hideWhenInactive:
            return "workspace.editor.enforcement.hide_when_inactive"
        case .quitWhenInactive:
            return "workspace.editor.enforcement.quit_when_inactive"
        }
    }

    private func enforcementDescription(for mode: WorkspaceEnforcementMode) -> LocalizedStringKey {
        switch mode {
        case .off:
            return "workspace.editor.enforcement.off.hint"
        case .arrangeOnly:
            return "workspace.editor.enforcement.arrange_only.hint"
        case .hideWhenInactive:
            return "workspace.editor.enforcement.hide_when_inactive.hint"
        case .quitWhenInactive:
            return "workspace.editor.enforcement.quit_when_inactive.hint"
        }
    }
}

/// Compact chord-capture field used inside the Workspace editor. Wraps the
/// existing V0.2 `HotkeyCaptureView` (which uses a callback-style NSView) and
/// adapts it to a `@Binding var chord: HotkeyBinding?` surface.
private struct HotkeyField: View {
    @Binding var chord: HotkeyBinding?
    @State private var recording: Bool = false

    var body: some View {
        HStack {
            Text("workspace.editor.hotkey").frame(width: 120, alignment: .leading)
            if recording {
                HotkeyCaptureView { binding in
                    chord = binding
                    recording = false
                }
                .frame(height: 24)
            } else {
                Text(chord?.displayString ?? String(localized: "workspace.editor.hotkey.none"))
                    .frame(minWidth: 80, alignment: .leading)
                    .foregroundStyle(chord == nil ? .secondary : .primary)
            }
            Spacer()
            Button(recording ? "workspace.editor.hotkey.cancel" : "workspace.editor.hotkey.record") {
                recording.toggle()
            }
            Button("workspace.editor.hotkey.clear") {
                chord = nil
                recording = false
            }
            .disabled(chord == nil)
        }
    }
}
