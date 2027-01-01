import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

/// "Suggest tags" from the request to the tags on the meeting.
@MainActor
struct MeetingAutoTaggingViewModelTests {
    private let container = TestModelContainer.make()
    private var context: ModelContext { container.mainContext }

    private func makeModel(_ reply: @escaping @Sendable () throws -> String) -> (MeetingAutoTaggingViewModel, ScriptedLLMProvider) {
        let llm = ScriptedLLMProvider(chat: { _, _ in try reply() })
        return (MeetingAutoTaggingViewModel(service: AutoTaggingService(resolveProvider: { _, _ in llm })), llm)
    }

    @Test func aSuggestionWaitsForReviewAndIsThenApplied() async throws {
        let meeting = MeetingFixtures.transcribed("Planning", in: context)
        let (model, llm) = makeModel { #"{"existing":[],"new":["Budget"]}"# }

        let run = model.suggest(for: meeting, context: context, provider: .openAI, model: "test")
        #expect(model.isRunning)
        #expect(model.suggest(for: meeting, context: context, provider: .openAI, model: "test") == nil, "one request at a time")
        await run?.value
        #expect(!model.isRunning)
        #expect(llm.chatCalls.count == 1)
        #expect(meeting.tags.isEmpty)

        let suggestion = try #require(model.suggestion)
        #expect(suggestion.newTagNames == ["Budget"])
        model.apply(suggestion, to: meeting, context: context)
        #expect(meeting.tags.map(\.name) == ["Budget"])
        #expect(model.suggestion == nil)
        #expect(model.error == nil)
    }

    @Test func aFailureIsShownAndACancellationIsNot() async {
        let meeting = MeetingFixtures.transcribed("Planning", in: context)
        let (failing, _) = makeModel { throw AppError.resourceUnavailable("test") }
        await failing.suggest(for: meeting, context: context, provider: .openAI, model: "test")?.value
        #expect(failing.error != nil)
        #expect(failing.suggestion == nil)
        #expect(!failing.isRunning)

        let (cancelled, _) = makeModel { throw CancellationError() }
        await cancelled.suggest(for: meeting, context: context, provider: .openAI, model: "test")?.value
        #expect(cancelled.error == nil)
        #expect(!cancelled.isRunning)
    }
}
