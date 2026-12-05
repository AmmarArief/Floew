import SwiftUI
import FloewCore

/// Settings → Layouts tab.
/// Uses a top horizontal layout selector strip above a full-width vertical
/// card editor (matching the FastLaunch tab) instead of a cramped middle list.
struct LayoutsTab: View {
    @EnvironmentObject var layoutVM: LayoutStoreViewModel
    @State private var selectedID: UUID?
    @State private var errorMessage: String?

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
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(layoutVM.layouts) { layout in
                    let isSelected = activeSelectionID == layout.id
                    LayoutPillTab(layout: layout, isSelected: isSelected) {
                        withAnimation(.easeOut(duration: 0.14)) {
                            selectedID = layout.id
                        }
                    }
                }

                Button(action: newLayout) {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                        Text("New")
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
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        if let id = activeSelectionID,
           let layout = layoutVM.layouts.first(where: { $0.id == id }) {
            LayoutDraftEditor(original: layout, layoutVM: layoutVM)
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

            Button("layouts.restore_defaults") {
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

/// Wrapper owning a local `@State draft` copy of the selected layout so edits
/// stay isolated from the store until Save.
private struct LayoutDraftEditor: View {
    @ObservedObject var layoutVM: LayoutStoreViewModel
    @State private var draft: CustomLayout
    @State private var lastSaved: CustomLayout
    @State private var errorMessage: String?

    init(original: CustomLayout, layoutVM: LayoutStoreViewModel) {
        self.layoutVM = layoutVM
        self._draft = State(initialValue: original)
        self._lastSaved = State(initialValue: original)
    }

    private var hasUnsavedChanges: Bool { draft != lastSaved }

    var body: some View {
        Group {
            if draft.customTree != nil {
                CustomLayoutCanvasEditor(
                    draft: $draft,
                    canSave: hasUnsavedChanges,
                    onSave: save,
                    onCancel: { draft = lastSaved }
                )
            } else {
                LayoutEditorView(
                    draft: $draft,
                    canSave: hasUnsavedChanges,
                    onSave: save,
                    onCancel: { draft = lastSaved }
                )
            }
        }
        .alert("common.error", isPresented: .constant(errorMessage != nil)) {
            Button("common.ok") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func save() {
        do {
            try layoutVM.store.update(draft)
            lastSaved = draft
        } catch let LayoutStoreError.hotkeyConflict(existingResource) {
            errorMessage = String(format: String(localized: "hotkeys.conflict"), existingResource)
        } catch {
            errorMessage = String(describing: error)
        }
    }
}
