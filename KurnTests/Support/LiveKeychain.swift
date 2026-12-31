import Foundation
import Synchronization
@testable import Kurn

/// Provider keys in memory, for the cloud live transcription tests.
final class LiveKeychain: KeychainAccessing {
    private let values: Mutex<[String: String]>

    init(_ values: [String: String]) { self.values = Mutex(values) }

    func get(_ account: String) -> KeychainReadOutcome {
        values.withLock { $0[account] }.map { .found($0) } ?? .absent
    }

    func set(_ value: String, for account: String) -> KeychainWriteOutcome {
        values.withLock { $0[account] = value }
        return .success
    }

    func delete(_ account: String) -> KeychainWriteOutcome {
        values.withLock { $0[account] = nil }
        return .success
    }

    @discardableResult
    func deleteAll() -> KeychainWriteOutcome {
        values.withLock { $0.removeAll() }
        return .success
    }
}
