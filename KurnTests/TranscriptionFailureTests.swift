//
//  TranscriptionFailureTests.swift
//  KurnTests
//
//  The failure classification `TranscriptionCoordinator` logs and acts on.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

struct TranscriptionFailureTests {
    @Test func logContextNamesEachFailureCategory() {
        #expect(TranscriptionFailure.logContext(for: .noAPIKey(provider: "OpenAI")).hasPrefix("missing API key"))
        #expect(TranscriptionFailure.logContext(for: .apiError(statusCode: 500, message: "x")).hasPrefix("provider API error 500"))
        #expect(TranscriptionFailure.logContext(for: .networkError(URLError(.timedOut))).hasPrefix("network error"))
        #expect(TranscriptionFailure.logContext(for: .transcriptionFailed("x")).hasPrefix("transcription engine failed"))
        #expect(TranscriptionFailure.logContext(for: .audioError("x")).hasPrefix("audio error"))
        #expect(TranscriptionFailure.logContext(for: .decodingError("x")).hasPrefix("decoding error"))
        #expect(TranscriptionFailure.logContext(for: .resourceUnavailable("x")).hasPrefix("resource unavailable"))
    }

    @Test func onlyAnExplicitCancellationPausesTheRun() {
        #expect(TranscriptionFailure.isResumableCancellation(.networkError(URLError(.cancelled))))
        #expect(!TranscriptionFailure.isResumableCancellation(.networkError(URLError(.timedOut))))
    }
}
