//
//  ChatRunRecordTracker.swift
//  Kurn
//
//  The `ChatRunRecord` of the chat run in progress: written `.running` into the
//  saved session when the run starts and closed when it settles, so a launch
//  sweep can tell a run a dead process left behind (`ChatRunRecovery`). Split
//  out of `MeetingChatViewModel`. Best effort: the question is already durable,
//  so a failed write is reported, never fatal.
//

import AgentHarness
import Foundation
import KurnCore
import SwiftData

@MainActor
final class ChatRunRecordTracker {
    private var current: (session: ChatSession, record: ChatRunRecord)?

    /// Writes the `.running` record of run `runID`, which answers `questionTurnID`.
    func begin(runID: UUID, questionTurnID: UUID, in session: ChatSession, context: ModelContext) {
        let record = ChatRunRecord(runID: runID.uuidString, questionTurnID: questionTurnID)
        current = (session, record)
        write(record, in: session, context: context)
    }

    /// Closes the current record with `state`, unless its session is gone.
    func finish(_ state: ChatRunRecord.State, context: ModelContext?) {
        guard let current else { return }
        self.current = nil
        let target = current.session
        guard let context, !target.isDeleted, target.modelContext != nil else { return }
        var updated = current.record
        updated.state = state
        write(updated, in: target, context: context)
    }

    private func write(_ record: ChatRunRecord, in target: ChatSession, context: ModelContext) {
        do {
            try SwiftDataAgentSessionStore(context: context).put(record.record(), in: target,
                                                                 expectedRevision: target.canonicalRevision)
        } catch {
            ReliabilityLog.record(ReliabilityEvent(
                operationID: OperationID(String(record.runID.prefix(8))), operation: "meeting_chat",
                stage: "run_record", outcome: .failed, code: "run_record_write_failed"
            ))
        }
    }
}
