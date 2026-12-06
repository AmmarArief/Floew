import AppKit
import Combine
import FloewCore
import Foundation
import ServiceManagement

/// Manages macOS Launch at Login via `SMAppService.mainApp`.
@MainActor
final class LaunchAtLoginController: ObservableObject {
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var requiresApproval: Bool = false
    @Published private(set) var lastError: String?

    init() {
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = (status == .enabled)
        requiresApproval = (status == .requiresApproval)
    }

    func setEnabled(_ enabled: Bool, language: AppLanguage) {
        lastError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            lastError = language.t(
                "Could not update Launch at login: \(error.localizedDescription)",
                id: "Gagal mengubah Buka saat login: \(error.localizedDescription)"
            )
        }
        refresh()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func clearError() {
        lastError = nil
    }
}
