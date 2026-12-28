import AppKit
import UserNotifications

/// The notification bubble that says Accessibility is off. Clicking it opens
/// the Accessibility page of System Settings. Without notification
/// permission (or when run outside the app bundle) it falls back to the
/// short glass notice.
final class PermissionNotice: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PermissionNotice()
    static let title = "TrackpadTool needs Accessibility"
    static let body = "macOS turned off the Accessibility permission, so gestures do nothing. Click to open System Settings and allow TrackpadTool again."
    private static let id = "accessibility-off"

    /// UNUserNotificationCenter stops the program when it has no bundle.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    func show() {
        guard let center = center else { showGlass(); return }
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { granted, error in
            if let error = error { Log.warn("Notification not allowed: \(error.localizedDescription)") }
            guard granted else {
                DispatchQueue.main.async { self.showGlass() }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = Self.title
            content.body = Self.body
            let request = UNNotificationRequest(identifier: Self.id, content: content, trigger: nil)
            center.add(request) { error in
                if let error = error {
                    Log.warn("Could not show the Accessibility notification: \(error.localizedDescription)")
                    DispatchQueue.main.async { self.showGlass() }
                }
            }
        }
    }

    /// Allowed again: the bubble no longer applies.
    func remove() {
        center?.removeDeliveredNotifications(withIdentifiers: [Self.id])
    }

    private func showGlass() {
        GlassHUD.shared.show(symbol: "lock", text: "Allow Accessibility for TrackpadTool in System Settings")
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.identifier == Self.id {
            DispatchQueue.main.async { ConflictChecker.openAccessibilitySettings() }
        }
        completionHandler()
    }

    /// Show it even while TrackpadTool is the active app.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}
