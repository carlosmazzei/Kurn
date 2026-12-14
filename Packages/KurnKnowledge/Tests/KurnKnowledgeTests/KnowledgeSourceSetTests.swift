import Foundation
import Testing
@testable import KurnKnowledge

struct KnowledgeSourceSetTests {
    private func candidates(_ ids: [UUID], token: String = "t") -> [KnowledgeSourceSet.Candidate] {
        ids.map { .init(id: $0, token: token) }
    }

    @Test func explicitSetKeepsOnlyExistingPickedMeetings() throws {
        let a = UUID(), b = UUID(), gone = UUID()
        let set = KnowledgeSourceSet(rule: .explicit([a, gone]))
        let resolved = try set.resolve(candidates([a, b]))
        #expect(resolved.idSet == [a])
    }

    @Test func librarySetFollowsControlsAndExclusionsWin() throws {
        let a = UUID(), b = UUID(), c = UUID()
        var controls = KnowledgeControls()
        controls.excludedMeetingIDs = [c]
        let resolved = try KnowledgeSourceSet(rule: .library(controls)).resolve(candidates([a, b, c]))
        #expect(resolved.idSet == [a, b])
        controls.includedMeetingIDs = []
        #expect(throws: KnowledgeSourceSet.Failure.empty) { try KnowledgeSourceSet(rule: .library(controls)).resolve(candidates([a])) }
    }

    @Test func aboveTheLimitIsRefusedNotTruncated() {
        let ids = (0..<5).map { _ in UUID() }
        let set = KnowledgeSourceSet(rule: .library(KnowledgeControls()), limit: 4)
        #expect(KnowledgeSourceSet(rule: .explicit([]), limit: 99).limit == KnowledgeSourceSet.maximumMeetings)
        #expect(throws: KnowledgeSourceSet.Failure.tooMany(limit: 4)) { try set.resolve(candidates(ids)) }
        #expect(KnowledgeSourceSet.maximumMeetings == 16)
    }

    @Test func rootDigestIsOrderIndependentAndNamesTheChangedMeeting() throws {
        let a = UUID(), b = UUID()
        let set = KnowledgeSourceSet(rule: .library(KnowledgeControls()))
        let one = try set.resolve([.init(id: a, token: "1"), .init(id: b, token: "2")])
        let reordered = try set.resolve([.init(id: b, token: "2"), .init(id: a, token: "1")])
        #expect(one == reordered && one.rootDigest.count == 16)
        let changed = try set.resolve([.init(id: a, token: "1"), .init(id: b, token: "3")])
        #expect(changed.rootDigest != one.rootDigest)
        #expect(changed.changedMeetings(from: one) == [b])
        let added = try set.resolve([.init(id: a, token: "1"), .init(id: b, token: "2"), .init(id: UUID(), token: "x")])
        #expect(added.changedMeetings(from: one).count == 1)
    }

    @Test func digestSeparatesLinesThatConcatenateAlike() {
        #expect(KnowledgeSourceSet.digest(["ab", "c"]) != KnowledgeSourceSet.digest(["a", "bc"]))
    }

    @Test func conflictingTokensForOneMeetingAreRefused() {
        let a = UUID()
        let set = KnowledgeSourceSet(rule: .library(KnowledgeControls()))
        #expect(throws: KnowledgeSourceSet.Failure.conflictingTokens(a)) {
            try set.resolve([.init(id: a, token: "1"), .init(id: a, token: "2")])
        }
        #expect((try? set.resolve([.init(id: a, token: "1"), .init(id: a, token: "1")]))?.meetingIDs == [a])
    }
}
