import AppKit
import SwiftUI
import FloewCore

/// Settings → Fast Launch presets tab.
///
/// Uses a horizontal preset selector strip above a full-width editor instead of
/// a three-column split, avoiding a mostly-empty middle list column and giving
/// the icon picker, layout strip, and app lists generous horizontal room.
struct WorkspacesTab: View {
    @ObservedObject var workspaceStore: WorkspaceStoreViewModel
    @ObservedObject var layoutStore: LayoutStoreViewModel
    let calendarPermissionRequester: () async -> Bool
    @State private var selectedID: UUID?
    @State private var errorMessage: String?
    @State private var autoSaveStatus: WorkspaceAutoSaveStatus = .idle

    private static let activeBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    private var sortedWorkspaces: [Workspace] {
        Workspace.sortedWithPinnedFirst(workspaceStore.workspaces)
    }

    private var activeSelectionID: UUID? {
        if let id = selectedID, sortedWorkspaces.contains(where: { $0.id == id }) {
            return id
        }
        return sortedWorkspaces.first?.id
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                presetStrip
                autoSaveBadge
            }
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
                selectedID = workspaceStore.workspaces.first?.id
            }
        }
        .onChange(of: selectedID) { _, _ in
            autoSaveStatus = .idle
        }
        .onChange(of: workspaceStore.workspaces) { _, workspaces in
            if let id = selectedID, workspaces.contains(where: { $0.id == id }) {
                return
            }
            selectedID = workspaces.first?.id
        }
        .toolbar {
            ToolbarItemGroup {
                Button(action: newWorkspace) {
                    Label("workspaces.new", systemImage: "plus")
                }
                .disabled(layoutStore.layouts.isEmpty)
                .help(layoutStore.layouts.isEmpty
                      ? "workspaces.new.disabled.hint"
                      : "workspaces.new")

                Button(action: duplicateSelected) {
                    Label("workspaces.duplicate", systemImage: "plus.square.on.square")
                }
                .disabled(activeSelectionID == nil)

                Button(action: deleteSelected) {
                    Image(systemName: "trash")
                }
                .disabled(activeSelectionID == nil)
            }
        }
        .alert("common.error", isPresented: .constant(errorMessage != nil)) {
            Button("common.ok") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var presetStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sortedWorkspaces) { workspace in
                    let isSelected = activeSelectionID == workspace.id
                    let hasValidLayout = layoutStore.layouts.contains(where: { $0.id == workspace.layoutID })
                    PresetPillTab(
                        workspace: workspace,
                        hasValidLayout: hasValidLayout,
                        isSelected: isSelected
                    ) {
                        withAnimation(.easeOut(duration: 0.14)) {
                            selectedID = workspace.id
                        }
                    }
                }

                Button(action: newWorkspace) {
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
                .disabled(layoutStore.layouts.isEmpty)
                .help("New Fast Launch preset")
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var autoSaveBadge: some View {
        if activeSelectionID != nil {
            Group {
                switch autoSaveStatus {
                case .idle:
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 11))
                        Text("Auto-save")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.tertiary)
                case .saving:
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10.5))
                        Text("Saving…")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                case .saved:
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                        Text("Saved")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color(red: 0.22, green: 0.78, blue: 0.44))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color(red: 0.22, green: 0.78, blue: 0.44).opacity(0.14))
                    )
                case .error(let message):
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                        Text("Not saved")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.red)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.red.opacity(0.14))
                    )
                    .help(message)
                }
            }
            .fixedSize()
            .animation(.easeInOut(duration: 0.16), value: autoSaveStatus)
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        if let id = activeSelectionID,
           let workspace = workspaceStore.workspaces.first(where: { $0.id == id }) {
            WorkspaceEditorView(
                workspace: workspace,
                workspaceStore: workspaceStore,
                layoutStore: layoutStore,
                calendarPermissionRequester: calendarPermissionRequester,
                saveStatus: $autoSaveStatus
            )
            .id(workspace.id)  // force re-init when selection changes so @State draft resets
        } else {
            VStack(spacing: 10) {
                Image(systemName: "bolt.circle")
                    .font(.system(size: 32))
                    .foregroundStyle(.tertiary)
                Text("No Fast Launch presets yet")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Button("Create Preset", action: newWorkspace)
                    .buttonStyle(.borderedProminent)
                    .disabled(layoutStore.layouts.isEmpty)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func newWorkspace() {
        guard let firstLayout = layoutStore.layouts.first else { return }
        let new = Workspace(
            name: String(localized: "workspaces.new.default_name"),
            layoutID: firstLayout.id
        )
        do {
            try workspaceStore.insert(new)
            selectedID = new.id
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private func duplicateSelected() {
        guard let id = activeSelectionID else { return }
        do {
            try workspaceStore.duplicate(id: id)
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private func deleteSelected() {
        guard let id = activeSelectionID else { return }
        do {
            try workspaceStore.delete(id: id)
            selectedID = workspaceStore.workspaces.first?.id
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private struct PresetPillTab: View {
        let workspace: Workspace
        let hasValidLayout: Bool
        let isSelected: Bool
        let action: () -> Void

        @State private var hovering = false

        private var safeSymbol: String {
            guard hasValidLayout else { return "exclamationmark.triangle.fill" }
            let name = workspace.resolvedIconName
            return NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil ? name : "bolt.fill"
        }

        var body: some View {
            Button(action: action) {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.1))
                            .frame(width: 24, height: 24)
                        Image(systemName: safeSymbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(
                                !hasValidLayout
                                    ? Color.red
                                    : (isSelected ? Color.white : Color.primary.opacity(0.9))
                            )
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(workspace.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isSelected ? .white : .primary)
                            .lineLimit(1)
                        if let chord = workspace.hotkey {
                            Text(chord.displayString)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(isSelected ? .white.opacity(0.82) : .secondary)
                        }
                    }

                    if workspace.isPinned {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color(red: 1.0, green: 0.80, blue: 0.24))
                    }

                    if !workspace.triggers.isEmpty {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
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
                return WorkspacesTab.activeBlue
            }
            return hovering ? Color.primary.opacity(0.12) : Color.primary.opacity(0.06)
        }
    }
}
