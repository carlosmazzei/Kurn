import Foundation
import Testing
@testable import KurnCore

struct ChatSourcePresentationTests {
    @Test(arguments: [(true, true, true), (false, true, false), (true, false, false), (false, false, false)])
    func chatNeedsSemanticSearchAndAnAgentProvider(enabled: Bool, usesHarness: Bool, expected: Bool) {
        #expect(ChatSourcePresentation.canChat(enabled: enabled, usesHarness: usesHarness) == expected)
    }

    private func localize(_ key: String) -> String {
        ["chat.sources.summary": "%d meetings · %@", "chat.sources.summary.one": "1 meeting · %@",
         "chat.sources.part.transcript": "Transcript", "chat.sources.part.summary": "Summary",
         "chat.sources.part.attachments": "Attachments",
         "chat.sources.parts.none": "No parts", "chat.sources.custom": "Custom parts"][key] ?? key
    }

    @Test func knowledgePolicyGatesOverridesAndMatchesValidationWithoutChangingStoredScope() {
        let id = UUID()
        let scope = ChatSourceScope(kind: .meetings, selectedIDs: [id], parts: [.knowledge, .summary], partOverrides: [id: [.knowledge]])
        let effective = ChatSourcePresentation.effectiveScope(scope, knowledgeEnabled: false)
        #expect(effective.parts == [.summary])
        #expect(effective.parts(for: id).isEmpty)
        #expect(scope.parts(for: id) == [.knowledge])
        #expect(ChatSourcePresentation.effectiveScope(scope, knowledgeEnabled: true) == scope)
        #expect(ChatSourcePresentation.validation(scope, resolvedMeetingIDs: [id], knowledgeEnabled: false) == .noParts)
        #expect(ChatSourcePresentation.validation(scope, resolvedMeetingIDs: [id], knowledgeEnabled: true) == nil)
        #expect(ChatSourcePresentation.validation(scope, resolvedMeetingIDs: []) == .noMeetings)
        #expect(ChatSourcePresentation.validationKey(.noMeetings) == "chat.sources.validation.meetings")
        #expect(ChatSourcePresentation.validationKey(.noParts) == "chat.sources.validation.parts")
    }

    @Test func summariesUseResolvedIDsEffectivePartsAndOverrideIndicators() {
        let first = UUID(), second = UUID(), other = UUID()
        let single = ChatSourceScope(kind: .meetings, selectedIDs: [first], parts: [.summary, .knowledge])
        #expect(ChatSourcePresentation.summary(single, resolvedMeetingIDs: [first, other], knowledgeEnabled: false,
                                                localize: localize) == "1 meeting · Summary")
        let library = ChatSourceScope(kind: .library, parts: [.transcript], partOverrides: [second: [.summary], other: [.knowledge]])
        #expect(ChatSourcePresentation.summary(library, resolvedMeetingIDs: [first, second], knowledgeEnabled: false,
                                                localize: localize) == "2 meetings · Transcript, Summary · Custom parts")
        #expect(ChatSourcePresentation.summary(single, resolvedMeetingIDs: [], knowledgeEnabled: false,
                                                localize: localize) == "0 meetings · No parts")
        let all = ChatSourceScope(kind: .library, parts: Set(ChatSourcePart.allCases))
        #expect(ChatSourcePresentation.summary(all, resolvedMeetingIDs: [first], knowledgeEnabled: false,
                                                localize: localize) == "1 meeting · Transcript, Summary, Attachments")
        #expect(ChatSourcePresentation.summary(all, resolvedMeetingIDs: [first],
                                                localize: localize).hasSuffix("Attachments, chat.sources.part.knowledge"))
    }

    @Test func partModeKeysAndMeetingSearch() {
        for part in ChatSourcePart.allCases { #expect(ChatSourcePresentation.partKey(part) == "chat.sources.part.\(part.rawValue)") }
        for kind in [ChatSourceScope.Kind.meetings, .tags, .folders, .library] {
            #expect(ChatSourcePresentation.modeKey(kind) == "chat.sources.mode.\(kind.rawValue)")
        }
        #expect(ChatSourcePresentation.matchesSearch(" \n ", title: "Planning"))
        #expect(ChatSourcePresentation.matchesSearch(" PLAN ", title: "Quarterly planning"))
        #expect(ChatSourcePresentation.matchesSearch("会议", title: "团队会议"))
        #expect(!ChatSourcePresentation.matchesSearch("Budget", title: "Planning"))
        #expect(!ChatSourcePresentation.matchesSearch("Plan", title: ""))
    }
}
