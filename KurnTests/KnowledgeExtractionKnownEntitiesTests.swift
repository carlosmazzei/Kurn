import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge
import KurnProviders
import Testing
@testable import Kurn

/// G2: the extraction input lists known entities under short IDs and maps the model's `knownEntity` back.
struct KnowledgeExtractionKnownEntitiesTests {
    private let context = KnowledgeExtractionContext(recordedAt: "2026-11-15T10:00:00Z", timeZone: "UTC", kind: .internalMeeting)
    private let budget = ContextBudget(inputTokens: 10_000, mapBlockTokens: 8_000)
    private let portal = KnowledgeEntityResolutionValue(id: UUID(), kind: .project, name: "Example Billing Portal", aliases: ["the portal"])
    private let lead = KnowledgeEntityResolutionValue(id: UUID(), kind: .person, name: "Example Lead")

    private static func allowed() -> KnowledgeExtractionAuthorization {
        KnowledgeExtractionAuthorization(featureEnabled: true,
            policies: [KnowledgeProcessingPolicy(allowedRemoteProviderIDs: [AIProvider.openAI.id], maxRemoteClassification: .confidential)],
            sourceClassifications: [.internal], userConsentedToRemote: true)
    }

    private static func root(_ call: ScriptedLLMProvider.ChatCall) throws -> [String: Any] {
        let content = try #require(call.messages.first?.content)
        return try #require(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
    }

    private static func reply(_ call: ScriptedLLMProvider.ChatCall, known: String?) throws -> String {
        let ids = try #require((root(call)["segments"] as? [[String: Any]])?.compactMap { $0["id"] as? String })
        var entity: [String: Any] = ["ref": "e1", "kind": "project", "name": "Billing portal", "aliases": []]
        if let known { entity["knownEntity"] = known }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "entities": [entity], "assertions": [],
                                                               "events": [], "examinedSegmentIDs": ids])
        return String(decoding: data, as: UTF8.self)
    }

    private func segments() -> [TranscriptSegment] {
        [TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 1, text: "The Example Billing Portal is open.")]
    }

    @Test func knownEntitiesAreOfferedUnderShortIDsAndMappedBack() async throws {
        let llm = ScriptedLLMProvider(chat: { call, _ in try Self.reply(call, known: "k1") })
        let result = try await KnowledgeExtractionService(knownEntities: [portal, lead]).extract(segments: segments(), language: "en",
            context: context, llm: llm, budget: budget, authorization: { Self.allowed() })
        #expect(result.passes.first?.entities.first?.knownEntity == portal.id.uuidString)
        let call = try #require(llm.chatCalls.first)
        #expect(call.systemPrompt.contains("knownEntity"))
        let offered = try #require((try Self.root(call)["context"] as? [String: Any])?["knownEntities"] as? [[String: Any]])
        #expect(offered.compactMap { $0["id"] as? String } == ["k1", "k2"])
        #expect(offered.first?["name"] as? String == "Example Billing Portal")
        #expect(offered.first?["aliases"] as? [String] == ["the portal"])
        #expect(offered.last?["kind"] as? String == "person")
        // No UUID of a known entity reaches the prompt.
        #expect(!call.messages[0].content.contains(portal.id.uuidString))
    }

    @Test func aKnownEntityOfAnotherKindIsDroppedAndNothingOfferedMeansNoList() async throws {
        let llm = ScriptedLLMProvider(chat: { call, _ in try Self.reply(call, known: "k2") })
        let result = try await KnowledgeExtractionService(knownEntities: [portal, lead]).extract(segments: segments(), language: "en",
            context: context, llm: llm, budget: budget, authorization: { Self.allowed() })
        #expect(result.passes.first?.entities.first?.knownEntity == nil)

        let plain = ScriptedLLMProvider(chat: { call, _ in try Self.reply(call, known: nil) })
        _ = try await KnowledgeExtractionService().extract(segments: segments(), language: "en", context: context,
            llm: plain, budget: budget, authorization: { Self.allowed() })
        let call = try #require(plain.chatCalls.first)
        #expect((try Self.root(call)["context"] as? [String: Any])?["knownEntities"] == nil)
    }

    @Test func anInventedKnownEntityIsRepairedThenRefused() async {
        let llm = ScriptedLLMProvider(chat: { call, _ in try Self.reply(call, known: "k9") })
        await #expect(throws: KnowledgeExtractionError.unknownReference) {
            try await KnowledgeExtractionService(knownEntities: [portal]).extract(segments: segments(), language: "en",
                context: context, llm: llm, budget: budget, authorization: { Self.allowed() })
        }
        #expect(llm.chatCalls.count == 2)
    }

    @Test func dealiasingMapsOnlyTheKnownEntityField() throws {
        let known = KnowledgeExtractionService.knownAliases([portal, lead])
        #expect(known == ["k1": portal.id.uuidString, "k2": lead.id.uuidString])
        let reply: [String: Any] = ["entities": [["ref": "k1", "name": "k2", "knownEntity": "k2"], ["ref": "e2", "knownEntity": "k7"]]]
        let mapped = try #require(try JSONSerialization.jsonObject(with: KnowledgeExtractionService.dealiased(
            JSONSerialization.data(withJSONObject: reply), aliases: [:], known: known)) as? [String: Any])
        let entities = try #require(mapped["entities"] as? [[String: Any]])
        #expect(entities[0]["knownEntity"] as? String == lead.id.uuidString)
        #expect(entities[0]["ref"] as? String == "k1")
        #expect(entities[0]["name"] as? String == "k2")
        #expect(entities[1]["knownEntity"] as? String == "k7")
    }
}
