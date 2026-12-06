import AppKit
import SwiftUI
import FloewCore

/// Settings → Layouts tab.
/// Uses a top horizontal layout selector strip above a full-width vertical
/// card editor (matching the Fast Launch tab) with live auto-save.
struct LayoutsTab: View {
    @EnvironmentObject var layoutVM: LayoutStoreViewModel
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @State private var selectedID: UUID?
    @State private var errorMessage: String?
    @State private var autoSaveStatus: SettingsAutoSaveStatus = .idle

    private var lang: AppLanguage { settingsVM.language }

    private var activeSelectionID: UUID? {
        if let id = selectedID, layoutVM.layouts.contains(where: { $0.id == id }) {
            return id
        }
        return layoutVM.layouts.first?.id
    }

    var body: some View {
        VStack(spacing: 0) {
            layoutStrip
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 10)

            Divider()
                .opacity(0.4)

            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if selectedID == nil {
                selectedID = layoutVM.layouts.first?.id
            }
        }
        .onChange(of: selectedID) { _, _ in
            autoSaveStatus = .idle
        }
        .onChange(of: layoutVM.layouts) { _, layouts in
            if let id = selectedID, layouts.contains(where: { $0.id == id }) {
                return
            }
            selectedID = layouts.first?.id
        }
        .toolbar { toolbarContent }
        .alert("common.error", isPresented: .constant(errorMessage != nil)) {
            Button("common.ok") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var layoutStrip: some View {
        let layouts = layoutVM.layouts
        let activeIndex = layouts.firstIndex(where: { $0.id == activeSelectionID }) ?? 0

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("\(lang.t("Layouts", id: "Layout")) (\(layouts.count))")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                if layouts.count > 4 {
                    Text(lang.t("· Scroll or use arrows to browse all", id: "· Geser atau pakai panah untuk lihat semua"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                if activeSelectionID != nil {
                    SettingsAutoSaveBadge(status: autoSaveStatus, language: lang)
                }
            }

            ScrollViewReader { proxy in
                HStack(spacing: 6) {
                    if layouts.count > 4 {
                        StripNavButton(
                            systemName: "chevron.left",
                            isDisabled: activeIndex <= 0,
                            helpText: "Previous layout"
                        ) {
                            let prevIdx = max(0, activeIndex - 1)
                            let targetID = layouts[prevIdx].id
                            withAnimation(.easeOut(duration: 0.18)) {
                                selectedID = targetID
                                proxy.scrollTo(targetID, anchor: .center)
                            }
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(spacing: 8) {
                            ForEach(layouts) { layout in
                                let isSelected = activeSelectionID == layout.id
                                LayoutPillTab(layout: layout, isSelected: isSelected) {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        selectedID = layout.id
                                        proxy.scrollTo(layout.id, anchor: .center)
                                    }
                                }
                                .id(layout.id)
                            }

                            Button(action: newLayout) {
                                HStack(spacing: 5) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(lang.t("New", id: "Baru"))
                                        .font(.system(size: 12, weight: .medium))
                                }
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                        .foregroundStyle(Color.primary.opacity(0.18))
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("layouts.new.template.help")
                        }
                        .padding(.vertical, 2)
                        .padding(.trailing, 8)
                    }
                    .mask(
                        HStack(spacing: 0) {
                            Rectangle()
                            LinearGradient(
                                colors: [.black, .black.opacity(0.25)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: layouts.count > 4 ? 22 : 0)
                        }
                    )

                    if layouts.count > 4 {
                        StripNavButton(
                            systemName: "chevron.right",
                            isDisabled: activeIndex >= layouts.count - 1,
                            helpText: "Next layout"
                        ) {
                            let nextIdx = min(layouts.count - 1, activeIndex + 1)
                            let targetID = layouts[nextIdx].id
                            withAnimation(.easeOut(duration: 0.18)) {
                                selectedID = targetID
                                proxy.scrollTo(targetID, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }

    private struct StripNavButton: View {
        let systemName: String
        let isDisabled: Bool
        let helpText: String
        let action: () -> Void

        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                Image(systemName: systemName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.primary.opacity(isDisabled ? 0.25 : 0.85))
                    .frame(width: 24, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(hovering && !isDisabled ? Color.primary.opacity(0.14) : Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isDisabled)
            .help(helpText)
            .onHover { hovering = $0 }
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        if let id = activeSelectionID,
           let layout = layoutVM.layouts.first(where: { $0.id == id }) {
            LayoutDraftEditor(
                original: layout,
                layoutVM: layoutVM,
                saveStatus: $autoSaveStatus
            )
            .id(layout.id)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "rectangle.split.2x2")
                    .font(.system(size: 32))
                    .foregroundStyle(.tertiary)
                Text("layouts.detail.empty")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Button("New Layout", action: newLayout)
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                newLayout()
            } label: { Image(systemName: "plus") }
                .help("layouts.new.template.help")

            Button {
                newCustomLayout()
            } label: { Image(systemName: "square.on.square.squareshape.controlhandles") }
                .help("layouts.new.custom.help")

            Button {
                deleteSelected()
            } label: { Image(systemName: "trash") }
                .disabled(activeSelectionID == nil)

            Button {
                resetSelectedSeed()
            } label: { Image(systemName: "arrow.counterclockwise") }
                .disabled(!isResettableSeedSelected)

            Button(lang.t("Restore Default Presets", id: "Pulihkan Layout Bawaan")) {
                do { try layoutVM.store.restoreDefaultPresets() }
                catch { errorMessage = String(describing: error) }
            }
        }
    }

    private var isResettableSeedSelected: Bool {
        guard let id = activeSelectionID,
              let layout = layoutVM.layouts.first(where: { $0.id == id }) else { return false }
        return layout.isPresetSeed && layout.isModified
    }

    private func newLayout() {
        let new = CustomLayout(
            id: UUID(),
            name: String(localized: "layouts.new.default_name"),
            template: .twoCol,
            slotProportions: LayoutTemplate.twoCol.defaultProportions,
            hotkey: nil,
            isPresetSeed: false,
            isModified: false
        )
        do {
            try layoutVM.store.insert(new)
            selectedID = new.id
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private func newCustomLayout() {
        let new = CustomLayout(
            id: UUID(),
            name: String(localized: "layouts.new.custom.default_name"),
            template: .single,
            slotProportions: [],
            hotkey: nil,
            isPresetSeed: false,
            isModified: false,
            customTree: .leaf
        )
        do {
            try layoutVM.store.insert(new)
            selectedID = new.id
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private func deleteSelected() {
        guard let id = activeSelectionID else { return }
        do {
            try layoutVM.store.delete(id: id)
            selectedID = layoutVM.layouts.first?.id
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private func resetSelectedSeed() {
        guard let id = activeSelectionID,
              let layout = layoutVM.layouts.first(where: { $0.id == id }),
              layout.isPresetSeed else { return }
        do { try layoutVM.store.resetSeed(id: id) }
        catch { errorMessage = String(describing: error) }
    }

    private struct LayoutPillTab: View {
        let layout: CustomLayout
        let isSelected: Bool
        let action: () -> Void

        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 8) {
                    LayoutThumbnail(
                        layout: layout,
                        size: CGSize(width: 24, height: 16),
                        tint: isSelected ? .white : SettingsTheme.accentBlue.opacity(0.9)
                    )

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(layout.name)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(isSelected ? .white : .primary)
                                .lineLimit(1)
                            if layout.isPresetSeed && layout.isModified {
                                Circle()
                                    .fill(isSelected ? Color.white.opacity(0.8) : SettingsTheme.accentBlue)
                                    .frame(width: 5, height: 5)
                                    .help("Modified")
                            }
                        }

                        if let chord = layout.hotkey {
                            Text(chord.displayString)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(isSelected ? .white.opacity(0.82) : .secondary)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(backgroundColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            isSelected ? Color.white.opacity(0.2) : Color.primary.opacity(0.09),
                            lineWidth: 0.75
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
        }

        private var backgroundColor: Color {
            if isSelected {
                return SettingsTheme.accentBlue
            }
            return hovering ? Color.primary.opacity(0.12) : Color.primary.opacity(0.06)
        }
    }
}

/// Wrapper owning a local `@State draft` copy of the selected layout that
/// auto-saves immediately on structural edits (template switch, canvas splits)
/// and debounces briefly (220 ms) while typing or dragging sliders / seams.
private struct LayoutDraftEditor: View {
    let original: CustomLayout
    @ObservedObject var layoutVM: LayoutStoreViewModel
    @Binding var saveStatus: SettingsAutoSaveStatus
    @State private var draft: CustomLayout
    @State private var lastSaved: CustomLayout
    @State private var debounceTask: Task<Void, Never>?
    @State private var savedBadgeTask: Task<Void, Never>?
    @State private var errorMessage: String?

    init(
        original: CustomLayout,
        layoutVM: LayoutStoreViewModel,
        saveStatus: Binding<SettingsAutoSaveStatus>
    ) {
        self.original = original
        self.layoutVM = layoutVM
        self._saveStatus = saveStatus
        self._draft = State(initialValue: original)
        self._lastSaved = State(initialValue: original)
    }

    var body: some View {
        Group {
            if draft.customTree != nil {
                CustomLayoutCanvasEditor(
                    draft: $draft,
                    onSubmitName: flushPendingSave
                )
            } else {
                LayoutEditorView(
                    draft: $draft,
                    onSubmitName: flushPendingSave
                )
            }
        }
        .onChange(of: draft) { _, newValue in
            handleDraftChange(newValue)
        }
        .onChange(of: original) { _, external in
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
            if draft != lastSaved,
               layoutVM.store.layouts.contains(where: { $0.id == original.id }) {
                try? layoutVM.store.update(draft)
            }
        }
        .alert("common.error", isPresented: .constant(errorMessage != nil)) {
            Button("common.ok") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func handleDraftChange(_ newValue: CustomLayout) {
        switch newValue.autoSaveMode(comparedTo: lastSaved) {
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
                try? await Task.sleep(for: .milliseconds(220))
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

    private func syncExternalUpdate(_ external: CustomLayout) {
        guard external != lastSaved else { return }
        // External mutations happen via Reset Seed, Restore Defaults, or Hotkeys tab.
        if draft == lastSaved {
            lastSaved = external
            draft = external
        } else if external.hotkey != lastSaved.hotkey {
            lastSaved.hotkey = external.hotkey
            draft.hotkey = external.hotkey
        } else if !external.isModified && lastSaved.isModified {
            // Reset seed clicked in the toolbar while editing.
            debounceTask?.cancel()
            debounceTask = nil
            lastSaved = external
            draft = external
        }
    }

    private func commitSave(_ candidate: CustomLayout) {
        guard candidate != lastSaved else {
            if saveStatus == .saving { saveStatus = .idle }
            return
        }
        guard layoutVM.store.layouts.contains(where: { $0.id == original.id }) else { return }
        do {
            try layoutVM.store.update(candidate)
            let persisted = layoutVM.store.layouts.first(where: { $0.id == original.id }) ?? candidate
            lastSaved = persisted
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
        } catch let LayoutStoreError.hotkeyConflict(existingResource) {
            let msg = String(format: String(localized: "hotkeys.conflict"), existingResource)
            errorMessage = msg
            saveStatus = .error(msg)
        } catch {
            let msg = String(describing: error)
            errorMessage = msg
            saveStatus = .error(msg)
        }
    }
}
