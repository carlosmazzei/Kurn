import Foundation
import KurnCore
import KurnKnowledge

extension AppSettings {
    /// The Knowledge Engine's feature flag (CLAUDE.md, "Knowledge Engine
    /// decisions"). **Off by default**: while it is off, `KnowledgePolicyEvaluator` refuses
    /// every Knowledge operation, local or remote.
    ///
    /// Stored in `UserDefaults` like the other toggles, and made observable by
    /// hand because an extension cannot hold the macro-generated storage.
    var knowledgeEnabled: Bool {
        get {
            access(keyPath: \.knowledgeEnabled)
            return defaults.bool(forKey: Keys.knowledgeEnabled)
        }
        set {
            withMutation(keyPath: \.knowledgeEnabled) {
                defaults.set(newValue, forKey: Keys.knowledgeEnabled)
            }
        }
    }

    /// Whether the Knowledge browser may write an export bundle (K6.2). Off by default; it
    /// becomes the local policy's `exportAllowed`, so `KnowledgePolicyEvaluator` refuses
    /// `.export` while it is off.
    var knowledgeExportEnabled: Bool {
        get {
            access(keyPath: \.knowledgeExportEnabled)
            return defaults.bool(forKey: Keys.knowledgeExportEnabled)
        }
        set {
            withMutation(keyPath: \.knowledgeExportEnabled) {
                defaults.set(newValue, forKey: Keys.knowledgeExportEnabled)
            }
        }
    }

    /// K7.6: whether entities a commit introduces are linked automatically to
    /// an exactly same-named existing entity of the same kind (people never;
    /// `KnowledgeAutomaticLinking` exact-name/exact-alias rules, names of at
    /// least two tokens). **On by default since 2026-12-13** — the holdout
    /// measured zero false positives over hundreds of negative pairs on two
    /// vendors and two seeds; a stored `false` stays false, flipping it never
    /// rewrites links already made, and every automatic link is listed in
    /// Review and undoable there. `bool(forKey:default:)` because an absent
    /// key must read `true` while an explicitly stored `false` must not.
    var knowledgeAutomaticExactLinks: Bool {
        get {
            access(keyPath: \.knowledgeAutomaticExactLinks)
            return defaults.bool(forKey: Keys.knowledgeAutomaticExactLinks, default: true)
        }
        set {
            withMutation(keyPath: \.knowledgeAutomaticExactLinks) {
                defaults.set(newValue, forKey: Keys.knowledgeAutomaticExactLinks)
            }
        }
    }

    /// Missing preferences use safe defaults. Corrupt/future preferences stay
    /// unreadable so an upgrade never silently widens the selected source ACL.
    var knowledgeControls: KnowledgeControls? {
        access(keyPath: \.knowledgeControls)
        guard let stored = defaults.object(forKey: "settings.knowledgeControls.v1") else { return KnowledgeControls() }
        guard let data = stored as? Data else { return nil }
        return try? KnowledgeControls.decode(data)
    }

    func saveKnowledgeControls(_ requested: KnowledgeControls) throws {
        guard let current = knowledgeControls, current.revision == requested.revision,
              current.generation == requested.generation else { throw KnowledgeControlsError.staleControls }
        var next = try requested.validated()
        next.revision += 1
        let data = try next.encoded()
        withMutation(keyPath: \.knowledgeControls) { defaults.set(data, forKey: "settings.knowledgeControls.v1") }
    }

    func resetKnowledgeControls() throws {
        knowledgeEnabled = false
        knowledgeExportEnabled = false
        knowledgeAutomaticExactLinks = false
        knowledgeModels = [:]
        var controls = KnowledgeControls()
        controls.generation = UUID().uuidString
        let data = try controls.encoded()
        withMutation(keyPath: \.knowledgeControls) { defaults.set(data, forKey: "settings.knowledgeControls.v1") }
    }

    var knowledgeProvider: AIProvider? {
        guard let controls = knowledgeControls else { return nil }
        return providers.first { $0.id == controls.providerID }
    }

    /// The model Knowledge reads meetings with, per provider, where the person chose one. Observable by hand like the
    /// toggles above.
    private(set) var knowledgeModels: [String: String] {
        get {
            access(keyPath: \.knowledgeModels)
            return defaults.decoded([String: String].self, forKey: Keys.knowledgeModels) ?? [:]
        }
        set {
            withMutation(keyPath: \.knowledgeModels) {
                if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: Keys.knowledgeModels) }
            }
        }
    }

    /// Whether Knowledge has its own model on this provider instead of following the one of summaries and chat.
    func hasOwnKnowledgeModel(for provider: AIProvider) -> Bool { knowledgeModels[provider.id]?.isEmpty == false }

    /// The model of extraction and page notes: the person's choice, else the provider's summary model.
    func knowledgeModel(for provider: AIProvider) -> String {
        if let own = knowledgeModels[provider.id], !own.isEmpty { return own }
        return summaryModel(for: provider)
    }

    /// nil (or an empty name) follows the summary model again. Knowledge already compiled is not marked out of date.
    func setKnowledgeModel(_ model: String?, for provider: AIProvider) {
        knowledgeModels[provider.id] = model.flatMap { $0.isEmpty ? nil : $0 }
    }
}
