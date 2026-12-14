//
//  ProviderCircuitBreaker.swift
//  Kurn
//

import Foundation
import KurnCore

enum ProviderAutomationTrigger: Equatable, Sendable {
    case automatic
    case explicit
}

enum ProviderCircuitFailure: Equatable, Sendable {
    case transient
    case ambiguous
    case configuration
    /// The request's own content outgrew the output limit (a very long
    /// meeting). The provider works, so it must not block other automatic
    /// work (titles, other meetings): the circuit stays as it is.
    case contentLimit

    init(error: Error) {
        guard let error = error as? AppError else {
            self = .transient
            return
        }
        switch error {
        case .ambiguousProviderResult:
            self = .ambiguous
        case .summaryTruncated, .generationTruncated:
            self = .contentLimit
        case .noAPIKey, .invalidProviderURL, .providerResponseTooLarge,
             .decodingError:
            self = .configuration
        case .apiError(let status, _):
            self = [400, 401, 403, 404, 422].contains(status) ? .configuration : .transient
        default:
            self = .transient
        }
    }
}

struct ProviderCircuitRecord: Codable, Equatable, Sendable {
    var consecutiveFailures: Int
    var blockedUntil: Date?
    var requiresExplicitRetry: Bool
}

protocol ProviderCircuitStateStoring: Sendable {
    func load() throws -> [String: ProviderCircuitRecord]
    func save(_ records: [String: ProviderCircuitRecord]) throws
}

final class UserDefaultsProviderCircuitStore: ProviderCircuitStateStoring, @unchecked Sendable {
    private static let key = "providerCircuit.records.v1"
    private let lock = NSLock()
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() throws -> [String: ProviderCircuitRecord] {
        try lock.withLock {
            guard let data = defaults.data(forKey: Self.key) else { return [:] }
            return try JSONDecoder().decode([String: ProviderCircuitRecord].self, from: data)
        }
    }

    func save(_ records: [String: ProviderCircuitRecord]) throws {
        try lock.withLock {
            let data = try JSONEncoder().encode(records)
            defaults.set(data, forKey: Self.key)
        }
    }
}

actor ProviderCircuitBreaker {
    static let shared = ProviderCircuitBreaker()
    static let transientDelays: [TimeInterval] = [300, 1_800, 7_200, 86_400]
    static let ambiguousDelay: TimeInterval = 86_400

    private let store: any ProviderCircuitStateStoring
    private let now: @Sendable () -> Date
    private var records: [String: ProviderCircuitRecord]
    private var storageHealthy: Bool

    init(
        store: any ProviderCircuitStateStoring = UserDefaultsProviderCircuitStore(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.now = now
        do {
            records = try store.load()
            storageHealthy = true
        } catch {
            records = [:]
            storageHealthy = false
            AppLog.persistence.atError.error("providerCircuit: state unreadable code=\(error.publicLogCode, privacy: .public); automatic cloud work disabled until it can be read")
        }
    }

    func allows(providerID: String, trigger: ProviderAutomationTrigger) -> Bool {
        if trigger == .explicit { return true }
        guard storageHealthy else { return false }
        guard let record = records[providerID] else { return true }
        if record.requiresExplicitRetry { return false }
        guard let blockedUntil = record.blockedUntil else { return true }
        return blockedUntil <= now()
    }

    func recordSuccess(providerID: String) {
        let wasOpen = records.removeValue(forKey: providerID) != nil
        if wasOpen {
            report(providerID: providerID, outcome: .succeeded, code: "circuit_closed")
        }
        if wasOpen || !storageHealthy { persist() }
    }

    func recordFailure(providerID: String, failure: ProviderCircuitFailure) {
        let previousFailures = records[providerID]?.consecutiveFailures ?? 0
        let failures = min(previousFailures + 1, Self.transientDelays.count)
        let record: ProviderCircuitRecord
        switch failure {
        case .contentLimit:
            return
        case .configuration:
            record = ProviderCircuitRecord(
                consecutiveFailures: failures,
                blockedUntil: nil,
                requiresExplicitRetry: true
            )
        case .ambiguous:
            record = ProviderCircuitRecord(
                consecutiveFailures: failures,
                blockedUntil: now().addingTimeInterval(Self.ambiguousDelay),
                requiresExplicitRetry: true
            )
        case .transient:
            record = ProviderCircuitRecord(
                consecutiveFailures: failures,
                blockedUntil: now().addingTimeInterval(Self.transientDelays[failures - 1]),
                requiresExplicitRetry: false
            )
        }
        records[providerID] = record
        let blockedFor = record.blockedUntil.map { max(0, Int($0.timeIntervalSince(now()))) }
        AppLog.persistence.atNotice.notice("providerCircuit: opened provider=\(providerID, privacy: .public) kind=\(String(describing: failure), privacy: .public) failures=\(failures, privacy: .public) blockedFor=\(blockedFor.map { "\($0)s" } ?? "none", privacy: .public) needsExplicitRetry=\(record.requiresExplicitRetry, privacy: .public)")
        report(providerID: providerID, outcome: .failed, attempt: failures, code: "circuit_open_\(failure)")
        persist()
    }

    func record(for providerID: String) -> ProviderCircuitRecord? {
        records[providerID]
    }

    /// Providers whose circuit is open, for the Health & Recovery surface:
    /// a block awaiting an explicit retry and a time-based backoff still
    /// running. The backoff clears itself, but it can last up to a day, and
    /// until it does an automatic run is refused with no other visible sign
    /// — so the person gets the reset option for it too.
    func blockedProviderIDs() -> [String] {
        let current = now()
        return records.filter { _, record in
            record.requiresExplicitRetry || (record.blockedUntil.map { $0 > current } ?? false)
        }.keys.sorted()
    }

    /// Clears any open circuit for `providerID`. A `.configuration` (or
    /// `.ambiguous`) failure sets `requiresExplicitRetry`, which `allows`
    /// honors forever regardless of `blockedUntil` — the only way out is an
    /// explicit trigger that happens to succeed, and until now the only one
    /// wired up was `WikiCoordinator.rebuildWiki()`. Automatic AI title
    /// generation has no explicit path at all, so fixing the underlying
    /// problem (a bad key, a wrong base URL) left it silently blocked
    /// forever. Called when the user edits that provider's config, since
    /// that is exactly the kind of change that could resolve a
    /// configuration failure.
    func reset(providerID: String) {
        guard records.removeValue(forKey: providerID) != nil else { return }
        persist()
    }

    /// Posted after every change to the circuit records, so a screen showing
    /// them (Health & Recovery) can reload instead of reading once on appear.
    nonisolated static let didChange = Notification.Name("ai.kurn.providerCircuit.didChange")

    private func persist() {
        defer { NotificationCenter.default.post(name: Self.didChange, object: nil) }
        do {
            try store.save(records)
            storageHealthy = true
        } catch {
            storageHealthy = false
            AppLog.persistence.atError.error("providerCircuit: state save failed code=\(error.publicLogCode, privacy: .public); automatic cloud work disabled until it can be written")
            report(providerID: "", outcome: .failed, code: "circuit_state_unwritable")
        }
    }

    /// `providerID` is a provider enum's raw value, never user content.
    private func report(providerID: String, outcome: ReliabilityEvent.Outcome, attempt: Int = 0, code: String) {
        ReliabilityLog.record(ReliabilityEvent(
            operationID: OperationID(providerID.isEmpty ? "circuit" : providerID),
            operation: "provider_circuit",
            stage: providerID,
            outcome: outcome,
            attempt: attempt,
            code: code
        ))
    }
}
