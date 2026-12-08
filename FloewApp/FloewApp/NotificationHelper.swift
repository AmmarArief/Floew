import AppKit
import UserNotifications

final class NotificationHelper: NSObject, UNUserNotificationCenterDelegate {
    private let statusItem: () -> NSStatusItem?

    init(statusItem: @escaping () -> NSStatusItem?) {
        self.statusItem = statusItem
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorizationIfNeeded() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    nonisolated static func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    nonisolated static func ensureAuthorization() async -> UNAuthorizationStatus {
        let center = UNUserNotificationCenter.current()
        let current = await center.notificationSettings().authorizationStatus
        if current == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            return await center.notificationSettings().authorizationStatus
        }
        return current
    }

    @MainActor
    static func openSystemNotificationSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications",
        ]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    /// Always present banners with sound even when Floew is the active app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func notifyNoWindows() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                if settings.authorizationStatus == .authorized {
                    self.postUN(
                        title: String(localized: "about.app_name"),
                        body: String(localized: "notification.no_windows")
                    )
                } else {
                    self.blinkStatusItem(tooltip: String(localized: "notification.no_windows"))
                }
            }
        }
    }

    /// Posts a banner with the given title + body when notifications are
    /// authorized; otherwise blinks the status item. Used by `WorkspaceActivator`
    /// and `RadarManager` completion alerts.
    func notify(title: String, body: String) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                if settings.authorizationStatus == .authorized {
                    self.postUN(title: title, body: body)
                } else {
                    self.blinkStatusItem(tooltip: title)
                }
            }
        }
    }

    private func postUN(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    @MainActor
    private func blinkStatusItem(tooltip: String) {
        guard let item = statusItem(), let button = item.button else { return }
        let oldAlpha = button.alphaValue
        let oldTooltip = button.toolTip
        button.toolTip = tooltip
        button.alphaValue = 0.3
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            button.alphaValue = oldAlpha
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            button.toolTip = oldTooltip
        }
    }
}
