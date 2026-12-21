//
//  UserNotificationKnowledgeAlerts.swift
//  Kurn
//
//  The notification-centre half of a Knowledge backfill's alert. Only wraps
//  `UNUserNotificationCenter`; when to post and what it says are decided by
//  `KnowledgeSettingsCoordinator` and `KnowledgeBatchAlert`.
//

import Foundation
import UserNotifications

@MainActor
final class UserNotificationKnowledgeAlerts: KnowledgeBatchAlertPosting {
    func prepare() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .provisional]) { _, _ in }
    }

    func post(_ alert: KnowledgeBatchAlert) {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString(alert.titleKey, comment: "Title of the notification a finished Knowledge backfill posts")
        content.body = alert.body
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: KnowledgeBatchAlert.identifier, content: content, trigger: nil)
        ) { _ in }
    }
}
