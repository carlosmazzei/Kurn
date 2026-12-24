import Foundation
import KurnCore
import KurnKnowledge
import Observation
import Synchronization
import Testing
@testable import Kurn

@MainActor
struct AppSettingsKnowledgeControlsTests {
    @Test func persistsControlsSeparatelyFromWikiAndSummaryProvider() throws {
        let defaults = try #require(UserDefaults(suiteName: "knowledge-controls-\(UUID())"))
        let settings = AppSettings(defaults: defaults)
        settings.aiProviderID = AIProvider.openAI.id
        var controls = try #require(settings.knowledgeControls)
        controls.automaticCompilation = true
        controls.excludedMeetingIDs = [UUID()]
        try settings.saveKnowledgeControls(controls)
        let restored = AppSettings(defaults: defaults)
        #expect(restored.knowledgeControls?.excludedMeetingIDs == controls.excludedMeetingIDs)
        #expect(restored.knowledgeControls?.automaticCompilation == true)
        #expect(restored.knowledgeProvider == .appleOnDevice && restored.aiProvider == .openAI)
        #expect(!restored.knowledgeEnabled)
    }

    @Test func corruptedWrongTypeAndFutureControlsRemainUnreadableUntilExplicitReset() throws {
        let settings = MeetingFixtures.isolatedSettings()
        let invalid: [Any] = ["wrong type", Data("{}".utf8), Data("{\"version\":999}".utf8)]
        for object in invalid {
            settings.defaults.set(object, forKey: "settings.knowledgeControls.v1")
            #expect(settings.knowledgeControls == nil && settings.knowledgeProvider == nil)
        }
        settings.knowledgeEnabled = true
        try settings.resetKnowledgeControls()
        #expect(!settings.knowledgeEnabled && settings.knowledgeControls?.automaticCompilation == false)
        #expect(settings.knowledgeProvider == .appleOnDevice)
    }

    @Test func staleDraftsIncludingPreResetDraftsCannotOverwriteCurrentScope() throws {
        let settings = MeetingFixtures.isolatedSettings()
        let original = try #require(settings.knowledgeControls)
        var next = original
        next.includedMeetingIDs = []
        try settings.saveKnowledgeControls(next)
        #expect(throws: KnowledgeControlsError.staleControls) { try settings.saveKnowledgeControls(original) }
        try settings.resetKnowledgeControls()
        #expect(throws: KnowledgeControlsError.staleControls) { try settings.saveKnowledgeControls(original) }
    }

    @Test func knowledgeFollowsTheSummaryModelUntilItHasItsOwn() throws {
        let defaults = try #require(UserDefaults(suiteName: "knowledge-model-\(UUID())"))
        let settings = AppSettings(defaults: defaults)
        settings.setSummaryModel("large", for: .anthropic)
        #expect(settings.knowledgeModel(for: .anthropic) == "large" && !settings.hasOwnKnowledgeModel(for: .anthropic))

        settings.setKnowledgeModel("small", for: .anthropic)
        settings.setSummaryModel("larger", for: .anthropic)
        let restored = AppSettings(defaults: defaults)
        #expect(restored.knowledgeModel(for: .anthropic) == "small" && restored.hasOwnKnowledgeModel(for: .anthropic))
        #expect(restored.summaryModel(for: .anthropic) == "larger")
        #expect(!restored.hasOwnKnowledgeModel(for: .openAI))

        restored.setKnowledgeModel("", for: .anthropic)
        #expect(restored.knowledgeModel(for: .anthropic) == "larger" && !restored.hasOwnKnowledgeModel(for: .anthropic))
    }

    @Test func resettingOrRemovingTheProviderForgetsTheKnowledgeModel() throws {
        let settings = MeetingFixtures.isolatedSettings()
        settings.setKnowledgeModel("small", for: .anthropic)
        try settings.resetKnowledgeControls()
        #expect(!settings.hasOwnKnowledgeModel(for: .anthropic))

        let custom = AIProvider.custom(displayName: "Example", kind: .openAICompatible, baseURLString: "https://example.com/v1")
        settings.addProvider(custom)
        settings.setKnowledgeModel("small", for: custom)
        settings.removeProvider(custom)
        #expect(!settings.hasOwnKnowledgeModel(for: custom))
    }

    @Test func editsAreObservableForLiveScopeAndPublicationInvalidation() throws {
        let settings = MeetingFixtures.isolatedSettings()
        let changed = KnowledgeControlsObservation()
        withObservationTracking { _ = settings.knowledgeControls } onChange: { changed.value.withLock { $0 = true } }
        var controls = try #require(settings.knowledgeControls)
        controls.isPaused = true
        try settings.saveKnowledgeControls(controls)
        #expect(changed.value.withLock { $0 })
    }
}

private final class KnowledgeControlsObservation: Sendable { let value = Mutex(false) }
