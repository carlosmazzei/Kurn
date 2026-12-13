//
//  WikiCoordinatorGenerationTests.swift
//  KurnTests
//
//  `WikiCoordinator` end to end over an in-memory store with a scripted LLM:
//  an article is built, kept when nothing changed, replaced in place when
//  forced, left alone when the provider fails, and the backfill and bulk
//  runs pick the meetings they should.
//

import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

@MainActor
struct WikiCoordinatorGenerationTests {

    private struct ProviderDown: Error {}

    @MainActor
    private struct Harness {
        let context: ModelContext
        let llm: ScriptedLLMProvider
        let settings: AppSettings
        let coordinator: WikiCoordinator

        init(usable: Bool = true, enabled: Bool = true, failing: Bool = false) {
            context = ModelContext(TestModelContainer.make())
            let llm = ScriptedLLMProvider(summarize: { _, index in
                if failing { throw ProviderDown() }
                return SummaryResult(sections: [SummarySection(title: "Decisions", items: ["decision \(index)"])])
            })
            self.llm = llm
            settings = MeetingFixtures.isolatedSettings()
            settings.wikiEnabled = enabled
            coordinator = WikiCoordinator(
                modelContext: context,
                appSettings: settings,
                providerCircuitBreaker: MeetingFixtures.freshCircuit(),
                wikiService: WikiService(summaryService: SummaryService(resolveProvider: { _, _ in llm })),
                isProviderUsable: { _ in usable }
            )
        }
    }

    // MARK: - Single meeting

    @Test func generatingBuildsAnArticleFromTheTranscript() async {
        let harness = Harness()
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        let outcome = await harness.coordinator.generate(meeting)
        #expect(outcome == .generated)
        let article = meeting.wikiArticle
        #expect(article?.bodyMarkdown.contains("decision 0") == true)
        #expect(article?.meetingTitleSnapshot == "Planning")
        #expect(harness.coordinator.articleCount() == 1)
        #expect(harness.coordinator.generatingMeetingIDs.isEmpty)
        #expect(harness.llm.summarizeCalls.first?.userPrompt.contains("we ship on monday") == true)
    }

    @Test func anUpToDateArticleIsNotRegenerated() async {
        let harness = Harness()
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        await harness.coordinator.generate(meeting)
        #expect(await harness.coordinator.generate(meeting) == .upToDate)
        #expect(harness.llm.summarizeCalls.count == 1)
    }

    @Test func forcingReplacesTheArticleInPlace() async {
        let harness = Harness()
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        await harness.coordinator.generate(meeting)
        let first = meeting.wikiArticle
        #expect(await harness.coordinator.generate(meeting, force: true) == .generated)
        #expect(meeting.wikiArticle === first)
        #expect(meeting.wikiArticle?.bodyMarkdown.contains("decision 1") == true)
        #expect(harness.coordinator.articleCount() == 1)
    }

    @Test func aMeetingWithoutTranscriptOrSettingsIsSkipped() async {
        let harness = Harness()
        let empty = Meeting(title: "Empty")
        harness.context.insert(empty)
        #expect(await harness.coordinator.generate(empty) == .notEligible(.noTranscript))

        let unconfigured = WikiCoordinator(modelContext: harness.context)
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        #expect(await unconfigured.generate(meeting) == .notEligible(.featureOff))
        #expect(harness.llm.summarizeCalls.isEmpty)
    }

    @Test func anExplicitFailureSurfacesAndKeepsNoArticle() async {
        let harness = Harness(failing: true)
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        #expect(await harness.coordinator.generate(meeting, trigger: .explicit).isFailure)
        #expect(meeting.wikiArticle == nil)
        #expect(harness.coordinator.lastError != nil)
    }

    @Test func theOutcomeSaysHowEachRunEnded() async {
        let harness = Harness()
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        #expect(harness.coordinator.outcomes[meeting.id] == nil)
        await harness.coordinator.generate(meeting, trigger: .explicit)
        #expect(harness.coordinator.outcomes[meeting.id]?.state == .succeeded)
        #expect(harness.coordinator.outcomes[meeting.id]?.operation == WikiCoordinator.operationName)
        // The same transcript again: an explicit run is told it is already current.
        await harness.coordinator.generate(meeting, trigger: .explicit)
        #expect(harness.coordinator.outcomes[meeting.id]?.state == .upToDate)
        harness.coordinator.dismissOutcome(for: meeting.id)
        #expect(harness.coordinator.outcomes[meeting.id] == nil)
    }

    @Test func aFailedRunPublishesItsCodeAndNeverStaysRunning() async {
        let harness = Harness(failing: true)
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        await harness.coordinator.generate(meeting, trigger: .explicit)
        guard case .failed(let code)? = harness.coordinator.outcomes[meeting.id]?.state else {
            Issue.record("expected a failed outcome")
            return
        }
        #expect(!code.isEmpty)
        #expect(harness.coordinator.outcomes[meeting.id]?.isRunning == false)
        // A dismissal only removes a finished outcome.
        harness.coordinator.dismissOutcome(for: UUID())
        #expect(harness.coordinator.outcomes[meeting.id] != nil)
    }

    @Test func anAutomaticSuccessIsPublishedButAnAutomaticSkipIsNot() async {
        let harness = Harness()
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        await harness.coordinator.generate(meeting)
        #expect(harness.coordinator.outcomes[meeting.id]?.state == .succeeded)
        harness.coordinator.dismissOutcome(for: meeting.id)
        await harness.coordinator.generate(meeting)
        #expect(harness.coordinator.outcomes[meeting.id] == nil)
    }

    @Test func generationOutcomesMapToTheSharedVocabulary() {
        typealias Outcome = WikiCoordinator.GenerationOutcome
        #expect(Outcome.generated.operationOutcome(operation: "x").state == .succeeded)
        #expect(Outcome.upToDate.operationOutcome(operation: "x").state == .upToDate)
        #expect(Outcome.notEligible(.noTranscript).operationOutcome(operation: "x").state == .skipped(code: "no_transcript"))
        #expect(Outcome.notEligible(.upToDate).operationOutcome(operation: "x").state == .upToDate)
        #expect(Outcome.deferred(code: "recording").operationOutcome(operation: "x").state == .skipped(code: "recording"))
        #expect(Outcome.failed(code: "offline").operationOutcome(operation: "x").state == .failed(code: "offline"))
        #expect(Outcome.failed(code: "offline").isFailure)
        #expect(!Outcome.upToDate.isFailure)
    }

    @Test func anAutomaticFailureStaysSilent() async {
        let harness = Harness(failing: true)
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        #expect(await harness.coordinator.generate(meeting).isFailure)
        #expect(harness.coordinator.lastError == nil)
    }

    // MARK: - Backfill and bulk runs

    @Test func backfillBuildsMissingArticles() async {
        let harness = Harness()
        MeetingFixtures.transcribed("A", in: harness.context)
        MeetingFixtures.transcribed("B", in: harness.context)
        harness.context.insert(Meeting(title: "No transcript"))
        await harness.coordinator.backfill()
        #expect(harness.coordinator.articleCount() == 2)
        #expect(!harness.coordinator.isBackfilling)
    }

    @Test func backfillIsBoundedPerActivation() async {
        let harness = Harness()
        for index in 0..<(WikiCoordinator.backfillBatchLimit + 2) {
            MeetingFixtures.transcribed("M\(index)", in: harness.context)
        }
        await harness.coordinator.backfill()
        #expect(harness.coordinator.articleCount() == WikiCoordinator.backfillBatchLimit)
    }

    @Test func theDefaultUsabilityCheckIsTheProvidersOwn() async {
        let context = ModelContext(TestModelContainer.make())
        let llm = ScriptedLLMProvider()
        let settings = MeetingFixtures.isolatedSettings()
        settings.wikiEnabled = true
        let coordinator = WikiCoordinator(
            modelContext: context,
            appSettings: settings,
            providerCircuitBreaker: MeetingFixtures.freshCircuit(),
            wikiService: WikiService(summaryService: SummaryService(resolveProvider: { _, _ in llm }))
        )
        MeetingFixtures.transcribed("Planning", in: context)
        await coordinator.rebuildWiki()
        #expect(coordinator.articleCount() == (settings.aiProvider.isUsable ? 1 : 0))
    }

    @Test func backfillDoesNothingWhenDisabledOrUnusable() async {
        let disabled = Harness(enabled: false)
        MeetingFixtures.transcribed("A", in: disabled.context)
        await disabled.coordinator.backfill()
        #expect(disabled.coordinator.articleCount() == 0)

        let unusable = Harness(usable: false)
        MeetingFixtures.transcribed("A", in: unusable.context)
        await unusable.coordinator.backfill()
        await unusable.coordinator.rebuildWiki()
        await unusable.coordinator.generateMissing()
        #expect(unusable.coordinator.articleCount() == 0)
        #expect(unusable.llm.summarizeCalls.isEmpty)
    }

    @Test func backfillStopsAtTheFirstFailure() async {
        let harness = Harness(failing: true)
        MeetingFixtures.transcribed("A", in: harness.context)
        MeetingFixtures.transcribed("B", in: harness.context)
        await harness.coordinator.backfill()
        #expect(harness.llm.summarizeCalls.count == 1)
    }

    @Test func generateMissingSkipsUpToDateMeetings() async {
        let harness = Harness()
        let done = MeetingFixtures.transcribed("Done", in: harness.context)
        await harness.coordinator.generate(done)
        MeetingFixtures.transcribed("Missing", in: harness.context)
        await harness.coordinator.generateMissing()
        #expect(harness.llm.summarizeCalls.count == 2)
        #expect(harness.coordinator.articleCount() == 2)
        #expect(harness.coordinator.bulkOperation == nil)
    }

    @Test func rebuildRegeneratesEveryTranscribedMeeting() async {
        let harness = Harness()
        let done = MeetingFixtures.transcribed("Done", in: harness.context)
        await harness.coordinator.generate(done)
        MeetingFixtures.transcribed("Other", in: harness.context)
        await harness.coordinator.rebuildWiki()
        #expect(harness.llm.summarizeCalls.count == 3)
        #expect(harness.coordinator.articleCount() == 2)
    }

    @Test func aBulkRunKeepsAnItemByItemResultUntilDismissed() async {
        let harness = Harness()
        let done = MeetingFixtures.transcribed("Done", in: harness.context)
        await harness.coordinator.generate(done)
        let missing = MeetingFixtures.transcribed("Missing", in: harness.context)
        await harness.coordinator.rebuildWiki()
        guard let run = harness.coordinator.lastBulkRun else {
            Issue.record("expected a bulk result")
            return
        }
        #expect(run.kind == .rebuildAll)
        #expect(run.report.doneCount == 2)
        #expect(run.report.outcome().state == .succeeded)
        #expect(run.titles[missing.id] == "Missing")
        #expect(run.report.retryIDs.isEmpty)
        harness.coordinator.dismissBulkRun()
        #expect(harness.coordinator.lastBulkRun == nil)
    }

    @Test func aBulkRunWithNothingToDoPublishesNothing() async {
        let harness = Harness()
        let meeting = MeetingFixtures.transcribed("Done", in: harness.context)
        await harness.coordinator.generate(meeting)
        await harness.coordinator.rebuildWiki()
        // Rebuild forces, so it regenerates; the missing-only path has nothing to do and publishes nothing.
        harness.coordinator.dismissBulkRun()
        await harness.coordinator.generateMissing()
        #expect(harness.coordinator.lastBulkRun == nil)
    }

    @Test func aBulkFailureStopsTheRunSaysWhyAndOffersARetry() async {
        let harness = Harness(failing: true)
        let first = MeetingFixtures.transcribed("First", in: harness.context)
        let second = MeetingFixtures.transcribed("Second", in: harness.context)
        await harness.coordinator.generateMissing()
        guard let run = harness.coordinator.lastBulkRun else {
            Issue.record("expected a bulk result")
            return
        }
        #expect(run.report.failures.count == 1)
        #expect(run.report.stoppedAfter?.processed == 1 && run.report.stoppedAfter?.total == 2)
        guard case .failed = run.report.outcome().state else {
            Issue.record("expected the run to read as failed")
            return
        }
        #expect(Set(run.report.retryIDs) == [first.id, second.id])
        #expect(harness.coordinator.bulkOperation == nil)
        // Retrying runs only what is left, in the same mode.
        await harness.coordinator.retryLastBulkRun()
        #expect(harness.coordinator.lastBulkRun?.kind == .missingOnly)
        #expect(harness.coordinator.lastBulkRun?.report.failures.count == 1)
    }

    @Test func retryingWithNothingLeftClearsTheResult() async {
        let harness = Harness()
        harness.coordinator.dismissBulkRun()
        await harness.coordinator.retryLastBulkRun()
        #expect(harness.coordinator.lastBulkRun == nil)
    }

    @Test func clearingRemovesEveryArticle() async {
        let harness = Harness()
        let meeting = MeetingFixtures.transcribed("Planning", in: harness.context)
        await harness.coordinator.generate(meeting)
        harness.coordinator.clearWiki()
        #expect(harness.coordinator.articleCount() == 0)
        #expect(meeting.wikiArticle == nil)
    }
}

// MARK: - Explicit-trigger observability

extension WikiCoordinatorGenerationTests {
    @Test func explicitGenerateWithADeferredQueueSurfacesTheReason() async {
        // A live recording makes the queue refuse the job (`recording`
        // deferral); an explicit tap must translate that into a readable
        // `lastError` tied to this meeting.
        let harness = Harness()
        harness.coordinator.jobQueue.setRecording(true)
        defer { harness.coordinator.jobQueue.setRecording(false) }
        let meeting = MeetingFixtures.transcribed("Deferred", in: harness.context)
        let outcome = await harness.coordinator.generate(meeting, trigger: .explicit, force: true)
        #expect(outcome == .deferred(code: "recording"))
        #expect(harness.coordinator.outcomes[meeting.id]?.state == .skipped(code: "recording"))
        guard case .wikiGenerationDeferred(let reason)? = harness.coordinator.lastError else {
            Issue.record("expected a wikiGenerationDeferred lastError")
            return
        }
        #expect(reason == "recording")
        #expect(harness.coordinator.lastErrorMeetingID == meeting.id)
        #expect(harness.coordinator.lastError?.errorDescription?.isEmpty == false)
    }

    @Test func aWriterWithoutAGrantReceivesNothingAndAnExplicitTapSaysWhy() async {
        // The Wiki is on, but its writer was never allowed to receive anything.
        let harness = Harness()
        harness.settings.wikiProviderID = AIProvider.openAI.id
        let meeting = MeetingFixtures.transcribed("Ungranted", in: harness.context)
        #expect(await harness.coordinator.generate(meeting) == .notEligible(.cloudReviewRequired))
        #expect(harness.coordinator.lastError == nil)
        #expect(harness.coordinator.outcomes[meeting.id] == nil)
        #expect(await harness.coordinator.generate(meeting, trigger: .explicit, force: true) == .notEligible(.cloudReviewRequired))
        guard case .wikiGenerationDeferred(let reason)? = harness.coordinator.lastError else {
            Issue.record("expected a wikiGenerationDeferred lastError")
            return
        }
        #expect(reason == "cloud_review_required")
        #expect(harness.llm.summarizeCalls.isEmpty)
    }

    @Test func explicitGenerateWithoutTranscriptSurfacesNoTranscript() async {
        let harness = Harness()
        let meeting = Meeting(title: "Empty")
        harness.context.insert(meeting)
        try? harness.context.save()
        let outcome = await harness.coordinator.generate(meeting, trigger: .explicit, force: true)
        #expect(outcome == .notEligible(.noTranscript))
        guard case .wikiGenerationDeferred(let reason)? = harness.coordinator.lastError else {
            Issue.record("expected a wikiGenerationDeferred lastError")
            return
        }
        #expect(reason == "no_transcript")
        #expect(harness.coordinator.lastErrorMeetingID == meeting.id)
    }

    @Test func automaticGenerateStaysSilentWhenDeferred() async {
        let harness = Harness()
        harness.coordinator.jobQueue.setRecording(true)
        defer { harness.coordinator.jobQueue.setRecording(false) }
        let meeting = MeetingFixtures.transcribed("Quiet", in: harness.context)
        let outcome = await harness.coordinator.generate(meeting)
        #expect(outcome == .deferred(code: "recording"))
        #expect(harness.coordinator.lastError == nil)
        #expect(harness.coordinator.lastErrorMeetingID == nil)
        #expect(harness.coordinator.outcomes[meeting.id] == nil)
    }

    @Test func aNewExplicitAttemptClearsThePreviousError() async {
        let harness = Harness()
        harness.coordinator.jobQueue.setRecording(true)
        defer { harness.coordinator.jobQueue.setRecording(false) }
        let meeting = MeetingFixtures.transcribed("Retry", in: harness.context)
        _ = await harness.coordinator.generate(meeting, trigger: .explicit, force: true)
        #expect(harness.coordinator.lastError != nil)
        // A second attempt clears first; since it also defers the error is
        // set again for the new attempt's own reason.
        _ = await harness.coordinator.generate(meeting, trigger: .explicit, force: true)
        #expect(harness.coordinator.lastErrorMeetingID == meeting.id)
    }
}
