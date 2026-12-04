import Foundation
import Testing

// Every time limit here is a backstop against a hang, not a duration: the suite
// starts with the whole parallel run, where a 3-core runner takes over a minute
// to give these tests a thread (68 s on a passing run, 130 s on a failing one).
struct ChatAgentModelSynchronizationTests {
    @Test(.timeLimit(.minutes(5))) func cancellationBeforeRegistrationCannotLoseItsSignal() async {
        let pause = ChatAgentCancellationPause()
        pause.cancel()
        await #expect(throws: CancellationError.self) { try await pause.wait() }
    }

    // The time limit is only a backstop against a hang: the test waits on the
    // pause's own registration signal, not on a deadline, so a starved runner
    // that parks the task late still passes, and a missing registration still
    // ends here instead of stalling the whole suite.
    @Test(.timeLimit(.minutes(5))) func registeredPauseEndsOnlyWhenItsTaskIsCancelled() async throws {
        let pause = ChatAgentCancellationPause()
        let task = Task { try await pause.wait() }
        defer { task.cancel() }
        await pause.waitUntilRegistered()
        #expect(pause.hasWaiter)
        #expect(!task.isCancelled)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!pause.hasWaiter)
    }

    @Test(.timeLimit(.minutes(5))) func registrationSignalWakesAWaiterAlreadySuspended() async throws {
        let pause = ChatAgentCancellationPause()
        let (queued, signalQueued) = AsyncStream.makeStream(of: Void.self)
        let signalled = Task { await pause.waitUntilRegistered(onEnqueued: { signalQueued.yield() }) }
        // The waiter is queued before the provider task exists, so the signal must wake a suspended caller.
        _ = await queued.first { _ in true }
        #expect(!pause.hasWaiter)
        let parked = Task { try await pause.wait() }
        await signalled.value
        #expect(pause.hasWaiter)
        parked.cancel()
        await #expect(throws: CancellationError.self) { try await parked.value }
    }

    @Test(.timeLimit(.minutes(5))) func aCancelledWaiterIsReleasedWithoutARegistration() async {
        let pause = ChatAgentCancellationPause()
        let (queued, signalQueued) = AsyncStream.makeStream(of: Void.self)
        let waiter = Task { await pause.waitUntilRegistered(onEnqueued: { signalQueued.yield() }) }
        _ = await queued.first { _ in true }
        waiter.cancel()
        await waiter.value
        #expect(!pause.hasWaiter)
    }

    @Test(.timeLimit(.minutes(5))) func registrationSignalDoesNotHangOnACancelledPause() async {
        let pause = ChatAgentCancellationPause()
        pause.cancel()
        await pause.waitUntilRegistered()
        #expect(!pause.hasWaiter)
    }
}
