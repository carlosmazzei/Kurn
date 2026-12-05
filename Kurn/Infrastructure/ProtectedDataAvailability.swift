import Foundation
import UIKit

/// Waits for iOS Data Protection to make `.completeUnlessOpen` files readable again.
enum ProtectedDataAvailability {
    @MainActor
    static func waitUntilAvailable(
        isAvailable: @MainActor () -> Bool = { UIApplication.shared.isProtectedDataAvailable },
        notificationCenter: NotificationCenter = .default
    ) async throws {
        let notifications = notificationCenter.notifications(
            named: UIApplication.protectedDataDidBecomeAvailableNotification
        )
        var iterator = notifications.makeAsyncIterator()
        guard !isAvailable() else { return }

        AppLog.transcription.atNotice.notice("protected data unavailable; waiting for unlock")
        while !isAvailable() {
            guard await iterator.next() != nil else { break }
        }
        try Task.checkCancellation()
    }
}
