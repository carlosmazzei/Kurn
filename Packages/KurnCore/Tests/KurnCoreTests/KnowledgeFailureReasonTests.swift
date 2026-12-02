import Foundation
import Testing
@testable import KurnCore

@Suite struct KnowledgeFailureReasonTests {
    @Test func interruptedCloudWorkSaysItNeedsAManualRetry() {
        #expect(KnowledgeFailureReason(code: "explicit_retry_required") == .retryRequired)
        #expect(KnowledgeFailureReason(code: "interrupted") == .interrupted)
        #expect(KnowledgeFailureReason(code: "user_cancelled") == .cancelling)
    }

    @Test func everyExtractionErrorIsExplainedNotGeneric() {
        let codes = ["invalid_json", "invalid_schema", "unsupported_version", "duplicate_reference",
                     "unknown_reference", "invalid_assertion", "invalid_evidence", "invalid_date",
                     "invalid_coverage", "response_too_large", "incomplete_coverage"]
        for code in codes {
            #expect(KnowledgeFailureReason(code: code) == .replyUnusable(code: code), "\(code)")
        }
    }

    @Test func sourceChangesGroupTogether() {
        for code in ["source_changed", "provider_changed", "policy_changed", "pipeline_changed",
                     "knowledge_source_changed", "knowledge_policy_changed", "knowledge_stale_revision",
                     "knowledge_obsolete_job", "stale_preview"] {
            #expect(KnowledgeFailureReason(code: code) == .changedMeanwhile, "\(code)")
        }
        #expect(KnowledgeFailureReason(code: "source_deleted") == .sourceMissing)
        #expect(KnowledgeFailureReason(code: "knowledge_source_not_ready") == .sourceNotReady)
    }

    @Test func storageAndSizeCodes() {
        #expect(KnowledgeFailureReason(code: "queue_storage_failed") == .storage(code: "queue_storage_failed"))
        #expect(KnowledgeFailureReason(code: "request_limit") == .tooLarge)
        #expect(KnowledgeFailureReason(code: "segment_exceeds_budget") == .tooLarge)
    }

    @Test func anUnknownCodeIsKeptSoItCanBeSearchedFor() {
        let reason = KnowledgeFailureReason(code: "NSCocoaErrorDomain#640")
        #expect(reason == .other(code: "NSCocoaErrorDomain#640"))
        #expect(reason.localization.argument == "NSCocoaErrorDomain#640")
        #expect(reason.message.contains("NSCocoaErrorDomain#640") || reason.message == "knowledge.failure.other")
    }

    @Test func retryableMatchesWhatAPersonCanDo() {
        #expect(KnowledgeFailureReason.retryRequired.isRetryable)
        #expect(!KnowledgeFailureReason.other(code: "x").isRetryable)
        #expect(!KnowledgeFailureReason.sourceMissing.isRetryable)
        #expect(!KnowledgeFailureReason.tooLarge.isRetryable)
    }

    @Test func deferredWikiErrorUsesTheTableForUnnamedCodes() {
        let error = AppError.wikiGenerationDeferred(reason: "explicit_retry_required")
        #expect(error.errorDescription == KnowledgeFailureReason.retryRequired.message)
        #expect(error.recoveryAction == .retry)
        #expect(AppError.wikiGenerationDeferred(reason: "source_deleted").recoveryAction == nil)
    }
}
