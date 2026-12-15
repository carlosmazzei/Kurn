//
//  UserNotificationCaptureAlerts.swift
//  Kurn
//
//  The notification-centre half of `CaptureContinuityGuard`'s alerts. Only
//  wraps `UNUserNotificationCenter`; which alert to post and when is decided
//  by the guard.
//

import Foundation
import UserNotifications

@MainActor
final class UserNotificationCaptureAlerts: CaptureAlertPosting {
    func prepare() {
        // Provisional: delivered quietly with no permission prompt, so a
        // capture started from the lock screen is never interrupted by one.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .provisional]) { _, _ in }
    }

    func post(_ alert: CaptureAlert) {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString(alert.titleKey, comment: "Title of an alert about a recording the system interrupted")
        content.body = NSLocalizedString(alert.bodyKey, comment: "Body of an alert about a recording the system interrupted")
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: alert.identifier, content: content, trigger: nil)
        ) { _ in }
    }
}
