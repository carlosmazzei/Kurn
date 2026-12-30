import SwiftUI

struct KnowledgeIdentityReviewView: View {
    let candidate: KnowledgeReviewRead.Candidate
    let allowsMutation: Bool
    let decide: (KnowledgeReviewCommand) -> Void
    @State private var confirming = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                identity(KnowledgeReviewCopy.text("combine"), name: candidate.source.name, aliases: candidate.source.aliases)
                identity(KnowledgeReviewCopy.text("keep"), name: candidate.target.name, aliases: candidate.target.aliases)
                Text(KnowledgeReviewCopy.text("merge_detail"))
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.Spacing.xs)
                actions.disabled(!allowsMutation).padding(.top, Theme.Spacing.s)
            }
            .padding(.horizontal, Theme.Spacing.screen).padding(.top, Theme.Spacing.l).padding(.bottom, Theme.Spacing.xxl)
        }
        .kurnPageBackground()
        .navigationTitle(KnowledgeReviewCopy.text("possible_match"))
        .navigationBarTitleDisplayMode(.inline)
        .kurnDialog(
            isPresented: $confirming,
            iconSystemName: "arrow.triangle.merge",
            iconTint: Theme.ink,
            title: String(format: KnowledgeReviewCopy.text("confirm_title"), candidate.source.name, candidate.target.name),
            message: KnowledgeReviewCopy.text("confirm_detail"),
            primaryTitle: KnowledgeReviewCopy.text("merge"),
            primaryAction: { decide(.merge(candidate.id)) },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
    }

    private func identity(_ title: String, name: String, aliases: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            SectionLabel(title)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(verbatim: name).font(Theme.headline).foregroundStyle(Theme.textPrimary)
                if !aliases.isEmpty {
                    Text(verbatim: aliases.joined(separator: " · ")).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            .kurnCard()
        }
    }

    /// Merging is the decision this screen exists for; keeping the two apart
    /// or reviewing again is the secondary one (Theme "Button language").
    @ViewBuilder
    private var actions: some View {
        if candidate.isDismissed {
            Button { decide(.reopen(candidate.id)) } label: {
                Text(KnowledgeReviewCopy.text("reopen")).font(Theme.calloutEmphasized).frame(maxWidth: .infinity).frame(minHeight: Theme.Metrics.touchTarget)
            }
            .inkSecondary()
            .accessibilityIdentifier("knowledge.review.reopen")
        } else {
            VStack(spacing: Theme.Spacing.group) {
                Button { decide(.dismiss(candidate.id)) } label: {
                    Text(KnowledgeReviewCopy.text("dismiss"))
                        .font(Theme.calloutEmphasized)
                        .frame(maxWidth: .infinity, minHeight: Theme.Metrics.touchTarget)
                }
                .inkSecondary()
                .accessibilityIdentifier("knowledge.review.dismiss")
                Button { confirming = true } label: {
                    Text(KnowledgeReviewCopy.text("merge")).font(Theme.calloutEmphasized).frame(maxWidth: .infinity).frame(minHeight: Theme.Metrics.touchTarget)
                }
                .inkProminent()
                .accessibilityIdentifier("knowledge.review.merge")
            }
        }
    }
}
