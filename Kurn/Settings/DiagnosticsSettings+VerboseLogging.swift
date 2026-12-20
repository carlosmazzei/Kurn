//
//  DiagnosticsSettings+VerboseLogging.swift
//  Kurn
//
//  "Log everything for an hour": raises `logLevel` to debug and puts it back by
//  itself. The previous level lives in the window (`VerboseLogWindow`), so a
//  process killed mid-window still returns to it at the next launch or
//  activation, and a person who reproduces a problem and forgets is not left
//  with debug logging on.
//

import Foundation
import KurnCore

extension DiagnosticsSettings {
    /// Starts a window at `now`. Starting while one runs keeps the level the
    /// first one would restore, so extending never records "debug" as the
    /// level to return to.
    func startVerboseLogging(now: Date = Date()) {
        let previous = verboseLogWindow?.previousLevel ?? logLevel.rawValue
        verboseLogWindow = .starting(at: now, previousLevel: previous)
        logLevel = .debug
        OperationLogStore.note("Diagnostics", "verbose_logging_started", level: .notice)
    }

    /// Ends the window now, restoring the remembered level.
    func stopVerboseLogging() {
        restoreLevelAndClearWindow(reason: "verbose_logging_stopped")
    }

    /// Ends the window when its time has passed. Safe to call on every launch
    /// and activation: with no window, or one still running, it does nothing.
    func endVerboseLoggingIfExpired(now: Date = Date()) {
        guard let window = verboseLogWindow, window.isExpired(at: now) else { return }
        restoreLevelAndClearWindow(reason: "verbose_logging_expired")
    }

    private func restoreLevelAndClearWindow(reason: String) {
        guard let window = verboseLogWindow else { return }
        // An unknown stored level falls back to the launch default rather than
        // leaving debug on.
        logLevel = LogLevel(rawValue: window.previousLevel) ?? .notice
        verboseLogWindow = nil
        OperationLogStore.note("Diagnostics", reason, level: .notice)
    }
}
