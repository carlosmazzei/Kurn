import Foundation
import Testing
import UIKit
@testable import Kurn

@MainActor
private final class AvailabilityState {
    var isAvailable: Bool
    private(set) var checkCount = 0
    private(set) var didReturn = false

    init(isAvailable: Bool) {
        self.isAvailable = isAvailable
    }

    func checkAvailability() -> Bool {
        checkCount += 1
        return isAvailable
    }

    func markReturned() {
        didReturn = true
    }
}

private struct ProtectedDataWaitTimedOut: Error {}

@MainActor
struct ProtectedDataAvailabilityTests {
    @Test func observesNoProtectedDataLossWithoutNotification() {
        let observation = ProtectedDataAvailability.observeLoss(notificationCenter: NotificationCenter())
        #expect(!observation.finish())
    }

    @Test func observesProtectedDataLossNotification() {
        let center = NotificationCenter()
        let observation = ProtectedDataAvailability.observeLoss(notificationCenter: center)
        center.post(
            name: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil
        )
        #expect(observation.finish())
    }

    @Test func finishRemovesObserverAndIsIdempotent() {
        let center = NotificationCenter()
        let observation = ProtectedDataAvailability.observeLoss(notificationCenter: center)
        #expect(!observation.finish())
        center.post(
            name: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil
        )
        #expect(!observation.finish())
    }

    @Test func returnsImmediatelyWhenProtectedDataIsAvailable() async throws {
        let state = AvailabilityState(isAvailable: true)
        try await ProtectedDataAvailability.waitUntilAvailable(
            isAvailable: { state.checkAvailability() },
            notificationCenter: NotificationCenter()
        )
        #expect(state.checkCount == 1)
    }

    @Test func waitsUntilProtectedDataBecomesAvailable() async throws {
        let center = NotificationCenter()
        let state = AvailabilityState(isAvailable: false)
        let waiter = makeWaiter(state: state, notificationCenter: center)
        defer { waiter.cancel() }
        let unlock = Task { @MainActor in
            try await Self.waitForChecks(2, in: state)
            state.isAvailable = true
            center.post(
                name: UIApplication.protectedDataDidBecomeAvailableNotification,
                object: nil
            )
        }

        try await unlock.value
        try await waiter.value
        #expect(state.didReturn)
    }

    @Test func ignoresUnlockNotificationsUntilProtectedDataIsAvailable() async throws {
        let center = NotificationCenter()
        let state = AvailabilityState(isAvailable: false)
        let waiter = makeWaiter(state: state, notificationCenter: center)
        defer { waiter.cancel() }

        try await Self.waitForChecks(2, in: state)
        center.post(
            name: UIApplication.protectedDataDidBecomeAvailableNotification,
            object: nil
        )
        try await Self.waitForChecks(3, in: state)
        #expect(!state.didReturn)

        state.isAvailable = true
        center.post(
            name: UIApplication.protectedDataDidBecomeAvailableNotification,
            object: nil
        )
        try await waiter.value
        #expect(state.didReturn)
    }

    @Test func cancellationWhileWaitingThrowsCancellationError() async throws {
        let state = AvailabilityState(isAvailable: false)
        let waiter = makeWaiter(state: state, notificationCenter: NotificationCenter())
        defer { waiter.cancel() }

        try await Self.waitForChecks(2, in: state)
        waiter.cancel()
        await #expect(throws: CancellationError.self) {
            try await waiter.value
        }
    }

    private func makeWaiter(
        state: AvailabilityState,
        notificationCenter: NotificationCenter
    ) -> Task<Void, Error> {
        Task { @MainActor in
            try await ProtectedDataAvailability.waitUntilAvailable(
                isAvailable: { state.checkAvailability() },
                notificationCenter: notificationCenter
            )
            state.markReturned()
        }
    }

    private static func waitForChecks(_ count: Int, in state: AvailabilityState) async throws {
        let deadline = ContinuousClock.now + .seconds(30)
        while state.checkCount < count {
            guard ContinuousClock.now < deadline else {
                throw ProtectedDataWaitTimedOut()
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
