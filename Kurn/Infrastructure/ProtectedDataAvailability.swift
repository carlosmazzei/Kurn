import Foundation
import UIKit

/// Tracks whether protected data became unavailable during an operation.
final class ProtectedDataLossObservation: @unchecked Sendable {
    private let notificationCenter: NotificationCenter
    private let lock = NSLock()
    private var observer: NSObjectProtocol?
    private var didObserveLoss = false

    init(notificationCenter: NotificationCenter) {
        self.notificationCenter = notificationCenter
        observer = notificationCenter.addObserver(
            forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.recordLoss()
        }
    }

    func finish() -> Bool {
        let (observer, didObserveLoss) = lock.withLock {
            let observer = self.observer
            self.observer = nil
            return (observer, self.didObserveLoss)
        }
        if let observer {
            notificationCenter.removeObserver(observer)
        }
        return didObserveLoss
    }

    private func recordLoss() {
        lock.withLock {
            didObserveLoss = true
        }
    }

    deinit {
        _ = finish()
    }
}

/// Waits for iOS Data Protection to make `.completeUnlessOpen` files readable again.
enum ProtectedDataAvailability {
    static func observeLoss(
        notificationCenter: NotificationCenter = .default
    ) -> ProtectedDataLossObservation {
        ProtectedDataLossObservation(notificationCenter: notificationCenter)
    }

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
