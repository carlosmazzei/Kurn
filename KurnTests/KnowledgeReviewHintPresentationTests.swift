import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// Each review hint kind has a title, an explanation and a glyph of its own.
struct KnowledgeReviewHintPresentationTests {
    @Test func everyKindHasItsOwnLocalizedWordingAndGlyph() {
        let kinds: [KnowledgeReviewHint.Kind] = [.conflict, .uncertainDate, .possibleReplacement]
        #expect(Set(kinds.map(\.copyKey)).count == kinds.count)
        #expect(Set(kinds.map(\.systemImage)).count == kinds.count)
        for kind in kinds {
            for key in ["knowledge.review." + kind.copyKey, "knowledge.review." + kind.copyKey + "_detail"] {
                #expect(NSLocalizedString(key, comment: "") != key, "\(key) is not localized")
            }
        }
        #expect(KnowledgeReviewHint.Kind.possibleReplacement.copyKey == "replacement")
    }
}
