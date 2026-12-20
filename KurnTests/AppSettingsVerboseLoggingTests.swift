//
//  AppSettingsVerboseLoggingTests.swift
//  KurnTests
//
//  The one-hour verbose window: it raises the level, remembers the level to
//  go back to, and ends by itself, including after a relaunch.
//

import Foundation
import Testing
import KurnCore
@testable import Kurn

@MainActor
struct AppSettingsVerboseLoggingTests {
    private let start = Date(timeIntervalSince1970: 2_000_000)

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "kurn-verbose-\(UUID().uuidString)") ?? .standard
    }

    @Test func startRaisesLevelAndRemembersThePreviousOne() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.diagnostics.logLevel = .error
        settings.diagnostics.startVerboseLogging(now: start)
        #expect(settings.diagnostics.logLevel == .debug)
        #expect(settings.diagnostics.verboseLogWindow?.previousLevel == "error")
        settings.diagnostics.stopVerboseLogging()
        AppLog.minimumLevel = .notice
    }

    @Test func extendingKeepsTheOriginalLevel() {
        let settings = AppSettings(defaults: makeDefaults())
        settings.diagnostics.logLevel = .info
        settings.diagnostics.startVerboseLogging(now: start)
        settings.diagnostics.startVerboseLogging(now: start.addingTimeInterval(600))
        #expect(settings.diagnostics.verboseLogWindow?.previousLevel == "info")
        #expect(settings.diagnostics.verboseLogWindow?.expiresAt == start.addingTimeInterval(600 + 3600))
        settings.diagnostics.stopVerboseLogging()
        #expect(settings.diagnostics.logLevel == .info)
        AppLog.minimumLevel = .notice
    }

    @Test func expiryRestoresTheLevelOnlyOnceTheHourHasPassed() {
        let settings = AppSettings(defaults: makeDefaults())
        settings.diagnostics.logLevel = .notice
        settings.diagnostics.startVerboseLogging(now: start)
        settings.diagnostics.endVerboseLoggingIfExpired(now: start.addingTimeInterval(3599))
        #expect(settings.diagnostics.logLevel == .debug)
        #expect(settings.diagnostics.verboseLogWindow != nil)
        settings.diagnostics.endVerboseLoggingIfExpired(now: start.addingTimeInterval(3600))
        #expect(settings.diagnostics.logLevel == .notice)
        #expect(settings.diagnostics.verboseLogWindow == nil)
        AppLog.minimumLevel = .notice
    }

    @Test func aWindowThatEndedWhileTheAppWasNotRunningEndsAtLaunch() {
        let defaults = makeDefaults()
        let first = AppSettings(defaults: defaults)
        first.diagnostics.logLevel = .error
        // Written in the past so the next launch finds it already over.
        first.diagnostics.startVerboseLogging(now: Date(timeIntervalSinceNow: -7200))
        let relaunched = AppSettings(defaults: defaults)
        #expect(relaunched.diagnostics.logLevel == .error)
        #expect(relaunched.diagnostics.verboseLogWindow == nil)
        AppLog.minimumLevel = .notice
    }

    @Test func aRunningWindowSurvivesARelaunch() {
        let defaults = makeDefaults()
        let first = AppSettings(defaults: defaults)
        first.diagnostics.startVerboseLogging(now: Date())
        let relaunched = AppSettings(defaults: defaults)
        #expect(relaunched.diagnostics.verboseLogWindow != nil)
        #expect(relaunched.diagnostics.logLevel == .debug)
        relaunched.diagnostics.stopVerboseLogging()
        AppLog.minimumLevel = .notice
    }

    @Test func unknownStoredLevelFallsBackInsteadOfLeavingDebugOn() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.diagnostics.verboseLogWindow = VerboseLogWindow(previousLevel: "nonsense", expiresAt: start)
        settings.diagnostics.endVerboseLoggingIfExpired(now: start)
        #expect(settings.diagnostics.logLevel == .notice)
        AppLog.minimumLevel = .notice
    }

    @Test func stopWithoutAWindowChangesNothing() {
        let settings = AppSettings(defaults: makeDefaults())
        settings.diagnostics.logLevel = .info
        settings.diagnostics.stopVerboseLogging()
        #expect(settings.diagnostics.logLevel == .info)
        AppLog.minimumLevel = .notice
    }
}
