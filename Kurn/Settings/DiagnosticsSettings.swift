//
//  DiagnosticsSettings.swift
//  Kurn
//
//  The diagnostics preferences, split out of `AppSettings`: the log level
//  `AppLog` filters by, the "log everything for an hour" window that restores
//  it, and the consent `DiagnosticsSubscriber` checks before keeping a
//  MetricKit report. `AppSettings.diagnostics` owns the one instance, under
//  the same `UserDefaults` keys as before.
//

import Foundation
import KurnCore
import Observation

@MainActor
@Observable
final class DiagnosticsSettings {
    private typealias Keys = AppSettings.Keys

    let defaults: UserDefaults

    /// Whether the user has opted in to on-device MetricKit diagnostic reports
    /// (crashes + hangs). Off by default: until this is `true`,
    /// `DiagnosticsSubscriber` discards every payload it receives instead of
    /// persisting it, so nothing is captured without explicit consent. Even
    /// when on, nothing leaves the device automatically — reports only leave
    /// via an explicit "Share" action on a specific report.
    var diagnosticReportsConsented: Bool {
        didSet {
            defaults.set(diagnosticReportsConsented, forKey: AppSettingsKeys.diagnosticReportsConsented)
        }
    }

    /// Minimum severity emitted by `AppLog`. Persisted here and pushed to
    /// `AppLog.minimumLevel` so the choice survives relaunches. `.off` disables
    /// all app logging.
    var logLevel: LogLevel {
        didSet {
            defaults.set(logLevel.rawValue, forKey: Keys.logLevel)
            AppLog.minimumLevel = logLevel
        }
    }

    /// The running "log everything for an hour" window, if any. It remembers the
    /// level to go back to; `endVerboseLoggingIfExpired(now:)` restores it.
    /// Kept apart from `logLevel` so a window that outlives the process is
    /// still ended by the next launch instead of leaving debug logging on.
    var verboseLogWindow: VerboseLogWindow? {
        didSet {
            if let window = verboseLogWindow {
                defaults.set(JSONStorage.encode(window), forKey: Keys.verboseLogWindow)
            } else {
                defaults.removeObject(forKey: Keys.verboseLogWindow)
            }
        }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        diagnosticReportsConsented = defaults.bool(forKey: AppSettingsKeys.diagnosticReportsConsented)
        // Fall back to the environment-derived default (set on `AppLog` at
        // launch) when the user hasn't chosen a level yet.
        let resolvedLogLevel = defaults.enumValue(forKey: Keys.logLevel, default: AppLog.minimumLevel)
        logLevel = resolvedLogLevel
        AppLog.minimumLevel = resolvedLogLevel
        verboseLogWindow = defaults.decoded(VerboseLogWindow.self, forKey: Keys.verboseLogWindow)
        // A window that ended while the app was not running ends at launch.
        endVerboseLoggingIfExpired()
    }
}
