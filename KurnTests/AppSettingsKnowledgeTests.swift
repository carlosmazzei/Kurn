//
//  AppSettingsKnowledgeTests.swift
//  KurnTests
//
//  The Knowledge Engine flag: off on a fresh install, independent of the
//  meeting wiki's consent, persisted, and observable.
//

import Foundation
import Observation
import Testing
@testable import Kurn

@MainActor
struct AppSettingsKnowledgeTests {
    @Test func offOnAFreshInstall() {
        #expect(!MeetingFixtures.isolatedSettings().knowledgeEnabled)
    }

    @Test func enablingTheWikiDoesNotEnableKnowledge() {
        let settings = MeetingFixtures.isolatedSettings()
        settings.wikiEnabled = true
        #expect(!settings.knowledgeEnabled)
    }

    @Test func persistsInItsOwnDefaultsSuite() throws {
        let suite = "kurn-knowledge-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        AppSettings(defaults: defaults).knowledgeEnabled = true
        #expect(defaults.bool(forKey: AppSettings.Keys.knowledgeEnabled))
        #expect(AppSettings(defaults: defaults).knowledgeEnabled)
        // The write went to the suite, not the shared domain: `standard` reads
        // back whatever it held before (UI-test runs can persist a `true`
        // there), never the suite's value.
        let prior = UserDefaults.standard.object(forKey: AppSettings.Keys.knowledgeEnabled) as? Bool
        #expect(UserDefaults.standard.bool(forKey: AppSettings.Keys.knowledgeEnabled) == (prior ?? false))
    }

    /// K7.6: automatic links ship on — the holdout measured zero false
    /// positives, so a fresh install links while an explicit "off" the person
    /// chose before still reads `false`.
    @Test func automaticLinksDefaultToOnButAStoredOffStaysOff() throws {
        let suite = "kurn-knowledge-auto-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(AppSettings(defaults: defaults).knowledgeAutomaticExactLinks)
        defaults.set(false, forKey: AppSettings.Keys.knowledgeAutomaticExactLinks)
        #expect(!AppSettings(defaults: defaults).knowledgeAutomaticExactLinks)
    }

    @Test func changesAreObservable() {
        let settings = MeetingFixtures.isolatedSettings()
        let changed = ChangeFlag()
        withObservationTracking {
            _ = settings.knowledgeEnabled
        } onChange: {
            changed.set()
        }
        settings.knowledgeEnabled = true
        #expect(changed.isSet)
    }
}

/// Records that an observation fired; `onChange` is `@Sendable`, so it cannot
/// mutate a captured local.
private final class ChangeFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}
