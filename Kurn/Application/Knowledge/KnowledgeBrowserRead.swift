import Foundation
import KurnCore
import KurnKnowledge

/// Routes carry identifiers only. Every destination is resolved again from the
/// currently authorized sources; navigation history is never a content cache.
enum KnowledgeBrowserRoute: Hashable, Sendable {
    case entity(UUID)
    /// The scoped timeline (K3.3), projected from the same pages as the reader.
    case timeline
    /// An entity's state compared between two days (K3.4).
    case compare(UUID)
    /// The relationships around an entity (K4.3), from the same pages.
    case graph(UUID)
    /// The communities of the same pages (K7.5), computed on read.
    case communities
    /// One community, addressed by its member hash.
    case community(String)
    case evidence(assertionID: UUID, evidenceID: UUID)
    case transcript(assertionID: UUID, evidenceID: UUID)

    var evidenceSelection: KnowledgeEvidenceSelection? {
        switch self {
        case .entity, .timeline, .compare, .graph, .communities, .community: nil
        case let .evidence(assertionID, evidenceID), let .transcript(assertionID, evidenceID):
            KnowledgeEvidenceSelection(assertionID: assertionID, evidenceID: evidenceID)
        }
    }
}

struct KnowledgeEvidenceSelection: Hashable, Sendable {
    let assertionID: UUID
    let evidenceID: UUID
}

struct KnowledgeEvidenceRead: Equatable, Sendable {
    let entry: KnowledgeWikiPage.Entry
    let evidence: KnowledgeWikiSnapshot.Evidence
    let meetingTitle: String
    let fileName: String
    let transcriptFingerprint: String
    let segments: [TranscriptSegment]
}

/// The occasion a meeting was recorded at (spec §20.1), for the graph's
/// context lanes. A meeting with no link is in context `unknown`.
struct KnowledgeBrowserContext: Equatable, Sendable {
    /// nil for the unknown context.
    let id: UUID?
    let kind: KnowledgeContextKind
    let name: String
    /// What its sources inherit; a meeting with no context is internal.
    var classification: KnowledgeClassification = .internal

    static let unknown = KnowledgeBrowserContext(id: nil, kind: .unknown, name: "")
}

struct KnowledgeBrowserRead: Equatable, Sendable {
    let meetingIDs: Set<UUID>
    let pages: [KnowledgeWikiPage]
    let meetingTitles: [UUID: String]
    /// Each meeting's context; a meeting missing here is in context `unknown`.
    let meetingContexts: [UUID: KnowledgeBrowserContext]

    /// The classification every selected meeting's knowledge inherits.
    var sourceClassifications: [KnowledgeClassification] {
        meetingIDs.sorted { $0.uuidString < $1.uuidString }.map { meetingContexts[$0]?.classification ?? .internal }
    }

    /// The canonical revision the read was taken at, kept even when it holds no visible claim.
    let revision: Int
    /// How many of the selected meetings hold at least one visible claim (K8.4), so "absent" is never read as
    /// "never said" for a meeting nothing was compiled from. Nil for an entity read, which holds one entity's claims
    /// only and cannot say.
    let meetingsWithKnowledge: Int?
    let selectedEvidence: KnowledgeEvidenceRead?
    let policyRevisionKey: String
    let allowsEmbedding: Bool
    /// Generated community overviews as published; a tool shows one only while it is current for the community it
    /// detects now. Orientation, never evidence.
    let communityNarratives: [KnowledgeCommunityNarrative.Narrative]
    /// The transcript segments each evidence cites, by evidence ID; read only for the chat's search, never for a page.
    let citedTurns: [UUID: [TranscriptSegment]]

    var searchCorpus: KnowledgeSearchCorpus {
        KnowledgeSearchCorpus(pages: pages, meetingIDs: meetingIDs, allowsEmbedding: allowsEmbedding)
    }

    init(meetingIDs: Set<UUID>, wiki: KnowledgeWikiSnapshot, meetingTitles: [UUID: String],
         narratives: [KnowledgeWikiNarrative] = [], communityNarratives: [KnowledgeCommunityNarrative.Narrative] = [],
         selectedEvidence: KnowledgeEvidenceRead? = nil, policyRevisionKey: String = "", allowsEmbedding: Bool = false,
         meetingContexts: [UUID: KnowledgeBrowserContext] = [:], onlyEntity: UUID? = nil,
         citedTurns: [UUID: [TranscriptSegment]] = [:]) throws {
        guard !meetingIDs.isEmpty, meetingIDs.count <= KnowledgeSourceSet.maximumMeetings, Set(meetingTitles.keys) == meetingIDs,
              Set(meetingContexts.keys).isSubset(of: meetingIDs),
              wiki.facts.allSatisfy({ meetingIDs.contains($0.source.meetingID) }) else { throw KnowledgeWikiStoreError.scopeDenied }
        // A published narrative that no longer validates against the current claims is dropped, never shown.
        let pages = try (try? KnowledgeWikiProjector.project(wiki, narratives: narratives)) ?? KnowledgeWikiProjector.project(wiki)
        if let selectedEvidence {
            guard pages.contains(where: { $0.sections.contains(where: { $0.entries.contains(selectedEvidence.entry) }) }),
                  selectedEvidence.entry.fact.source.evidence.contains(selectedEvidence.evidence) else {
                throw KnowledgeWikiStoreError.scopeDenied
            }
        }
        self.meetingIDs = meetingIDs
        // An entity read holds the claims of one entity and its neighbours' names, so only its own page is complete.
        self.pages = pages.filter { onlyEntity == nil || $0.entity.id == onlyEntity }.sorted {
            let left = KnowledgeEntityResolver.normalizedName($0.entity.name)
            let right = KnowledgeEntityResolver.normalizedName($1.entity.name)
            return left == right ? $0.entity.id.uuidString < $1.entity.id.uuidString : left < right
        }
        self.meetingTitles = meetingTitles
        self.meetingContexts = meetingContexts
        revision = wiki.revision
        meetingsWithKnowledge = onlyEntity == nil ? Set(wiki.facts.map(\.source.meetingID)).count : nil
        self.selectedEvidence = selectedEvidence
        self.policyRevisionKey = policyRevisionKey
        self.allowsEmbedding = allowsEmbedding
        self.communityNarratives = communityNarratives
        self.citedTurns = citedTurns
    }
}

enum KnowledgeBrowserLoadState: Equatable, Sendable {
    case idle, loading, unavailable
    case loaded(KnowledgeBrowserRead)
}
