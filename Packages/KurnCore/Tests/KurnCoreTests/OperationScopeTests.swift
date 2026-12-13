//
//  OperationScopeTests.swift
//  KurnCoreTests
//
//  OF1: one scope, one ID, measured time, content-free events.
//

import Foundation
import Testing
@testable import KurnCore

@Suite(.serialized)
struct OperationScopeTests {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [ReliabilityEvent] = []
        func add(_ event: ReliabilityEvent) { lock.lock(); stored.append(event); lock.unlock() }
        func events(of operation: String) -> [ReliabilityEvent] {
            lock.lock(); defer { lock.unlock() }
            return stored.filter { $0.operation == operation }
        }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var now = Date(timeIntervalSince1970: 1_700_000_000)
        func tick(_ seconds: TimeInterval) { lock.lock(); now = now.addingTimeInterval(seconds); lock.unlock() }
        func read() -> Date { lock.lock(); defer { lock.unlock() }; return now }
    }

    private func capture(_ body: (Box) -> Void) {
        let box = Box()
        ReliabilityLog.handler = { box.add($0) }
        defer { ReliabilityLog.handler = nil }
        body(box)
    }

    @Test func aRunKeepsOneIDAcrossBeginStepAndEnd() {
        capture { box in
            let clock = Clock()
            let scope = OperationScope.begin("scope_test_a", subject: "ab12cd34", clock: { clock.read() })
            clock.tick(2)
            scope.step("provider")
            clock.tick(1.5)
            scope.succeed()
            let events = box.events(of: "scope_test_a")
            #expect(events.map(\.outcome) == [.started, .started, .succeeded])
            #expect(events.map(\.stage) == ["", "provider", ""])
            #expect(Set(events.map(\.operationID)).count == 1)
            #expect(events.allSatisfy { $0.subject == "ab12cd34" })
            #expect(events[0].elapsedSeconds == nil)
            #expect(events[1].elapsedSeconds == 2)
            #expect(events[2].elapsedSeconds == 3.5)
        }
    }

    @Test func failureCancellationAndSkipCarryTheirCode() {
        capture { box in
            let failing = OperationScope.begin("scope_test_b")
            failing.fail(code: "provider_unavailable", stage: "provider")
            let cancelled = OperationScope.begin("scope_test_c")
            cancelled.cancel()
            let skipped = OperationScope.begin("scope_test_d")
            skipped.skip(code: "already_current")

            let failed = box.events(of: "scope_test_b").last
            #expect(failed?.outcome == .failed)
            #expect(failed?.code == "provider_unavailable")
            #expect(failed?.stage == "provider")
            #expect(box.events(of: "scope_test_c").last?.outcome == .cancelled)
            #expect(box.events(of: "scope_test_c").last?.code == nil)
            #expect(box.events(of: "scope_test_d").last?.code == "already_current")
        }
    }

    @Test func anExistingIDIsKept() {
        capture { box in
            let scope = OperationScope.begin("scope_test_e", id: OperationID("abcd1234"))
            scope.succeed()
            #expect(box.events(of: "scope_test_e").allSatisfy { $0.operationID.value == "abcd1234" })
            #expect(scope.id.value == "abcd1234")
        }
    }

    @Test func elapsedNeverGoesNegative() {
        let clock = Clock()
        let scope = OperationScope.begin("scope_test_f", clock: { clock.read() })
        clock.tick(-5)
        #expect(scope.elapsed == 0)
    }

    @Test func theSubjectReachesTheLogLineAndSurvivesCoding() throws {
        let event = ReliabilityEvent(
            operationID: OperationID("abcd1234"), operation: "wiki_generation", outcome: .failed,
            code: "x", subject: "ab12cd34"
        )
        #expect(event.logLine == "wiki_generation: failed run=abcd1234 subject=ab12cd34 code=x")
        let decoded = try JSONDecoder().decode(ReliabilityEvent.self, from: JSONEncoder().encode(event))
        #expect(decoded.subject == "ab12cd34")
    }

    @Test func anEventStoredBeforeSubjectsExistedStillDecodes() throws {
        let json = #"{"operationID":{"value":"abcd1234"},"operation":"op","stage":"","outcome":"started","attempt":0,"recordedAt":0}"#
        let event = try JSONDecoder().decode(ReliabilityEvent.self, from: Data(json.utf8))
        #expect(event.subject == nil)
    }
}
