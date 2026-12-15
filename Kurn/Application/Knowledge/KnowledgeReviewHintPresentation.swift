import KurnCore
import KurnKnowledge

/// The wording and glyph of each review hint kind in the Knowledge review inbox (CLAUDE.md, "Knowledge review
/// inbox (K2.6)"). Kept here, beside the read it presents, so the view only binds it.
extension KnowledgeReviewHint.Kind {
    /// The `knowledge.review.` key of the hint's title; its explanation is the same key with `_detail`.
    var copyKey: String {
        switch self {
        case .conflict: "conflict"
        case .uncertainDate: "date"
        case .possibleReplacement: "replacement"
        }
    }

    var systemImage: String {
        switch self {
        case .conflict: "exclamationmark.triangle"
        case .uncertainDate: "calendar"
        case .possibleReplacement: "arrow.left.arrow.right"
        }
    }
}
