import Foundation
import Testing

struct ChatAgentModelSynchronizationTests {
    @Test(.timeLimit(.minutes(1))) func cancellationBeforeRegistrationCannotLoseItsSignal() async {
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

    @Test(.timeLimit(.minutes(1))) func registrationSignalWakesAWaiterThatArrivedFirst() async throws {
        let pause = ChatAgentCancellationPause()
        let signalled = Task { await pause.waitUntilRegistered() }
        let parked = Task { try await pause.wait() }
        await signalled.value
        #expect(pause.hasWaiter)
        parked.cancel()
        await #expect(throws: CancellationError.self) { try await parked.value }
    }

    @Test(.timeLimit(.minutes(1))) func registrationSignalDoesNotHangOnACancelledPause() async {
        let pause = ChatAgentCancellationPause()
        pause.cancel()
        await pause.waitUntilRegistered()
        #expect(!pause.hasWaiter)
    }
}
