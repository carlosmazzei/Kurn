//
//  OperationFailureIndex.swift
//  KurnCore
//
//  OF2.4: a transcription failure used to live only in memory, so after a
//  relaunch the recording row could say that it failed but not why. The
//  reliability store already keeps every run's fixed failure code under an
//  opaque subject; this reads it back, so no schema change is needed. Pure and
//  content-free: it only ever sees codes and opaque references.
//

import Foundation

public enum OperationFailureIndex {
    /// The most recent failure code of `operation` per subject. A later
    /// success, cancellation or retry of the same subject clears an earlier
    /// failure, so a recording that has since been transcribed shows none.
    public static func latestFailureCodes(
        in events: [ReliabilityEvent], operation: String
    ) -> [String: String] {
        var codes: [String: String] = [:]
        for event in events.sorted(by: { $0.recordedAt < $1.recordedAt }) where event.operation == operation {
            guard let subject = event.subject else { continue }
            switch event.outcome {
            case .failed:
                if let code = event.code, !code.isEmpty { codes[subject] = code } else { codes[subject] = nil }
            case .succeeded, .cancelled, .retried, .started:
                codes[subject] = nil
            }
        }
        return codes
    }
}
