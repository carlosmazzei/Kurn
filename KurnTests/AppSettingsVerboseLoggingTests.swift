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
        settings.logLevel = .error
        settings.startVerboseLogging(now: start)
        #expect(settings.logLevel == .debug)
        #expect(settings.verboseLogWindow?.previousLevel == "error")
        settings.stopVerboseLogging()
        AppLog.minimumLevel = .notice
    }

    @Test func extendingKeepsTheOriginalLevel() {
        let settings = AppSettings(defaults: makeDefaults())
        settings.logLevel = .info
        settings.startVerboseLogging(now: start)
        settings.startVerboseLogging(now: start.addingTimeInterval(600))
        #expect(settings.verboseLogWindow?.previousLevel == "info")
        #expect(settings.verboseLogWindow?.expiresAt == start.addingTimeInterval(600 + 3600))
        settings.stopVerboseLogging()
        #expect(settings.logLevel == .info)
        AppLog.minimumLevel = .notice
    }

    @Test func expiryRestoresTheLevelOnlyOnceTheHourHasPassed() {
        let settings = AppSettings(defaults: makeDefaults())
        settings.logLevel = .notice
        settings.startVerboseLogging(now: start)
        settings.endVerboseLoggingIfExpired(now: start.addingTimeInterval(3599))
        #expect(settings.logLevel == .debug)
        #expect(settings.verboseLogWindow != nil)
        settings.endVerboseLoggingIfExpired(now: start.addingTimeInterval(3600))
        #expect(settings.logLevel == .notice)
        #expect(settings.verboseLogWindow == nil)
        AppLog.minimumLevel = .notice
    }

    @Test func aWindowThatEndedWhileTheAppWasNotRunningEndsAtLaunch() {
        let defaults = makeDefaults()
        let first = AppSettings(defaults: defaults)
        first.logLevel = .error
        // Written in the past so the next launch finds it already over.
        first.startVerboseLogging(now: Date(timeIntervalSinceNow: -7200))
        let relaunched = AppSettings(defaults: defaults)
        #expect(relaunched.logLevel == .error)
        #expect(relaunched.verboseLogWindow == nil)
        AppLog.minimumLevel = .notice
    }

    @Test func aRunningWindowSurvivesARelaunch() {
        let defaults = makeDefaults()
        let first = AppSettings(defaults: defaults)
        first.startVerboseLogging(now: Date())
        let relaunched = AppSettings(defaults: defaults)
        #expect(relaunched.verboseLogWindow != nil)
        #expect(relaunched.logLevel == .debug)
        relaunched.stopVerboseLogging()
        AppLog.minimumLevel = .notice
    }

    @Test func unknownStoredLevelFallsBackInsteadOfLeavingDebugOn() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.verboseLogWindow = VerboseLogWindow(previousLevel: "nonsense", expiresAt: start)
        settings.endVerboseLoggingIfExpired(now: start)
        #expect(settings.logLevel == .notice)
        AppLog.minimumLevel = .notice
    }

    @Test func stopWithoutAWindowChangesNothing() {
        let settings = AppSettings(defaults: makeDefaults())
        settings.logLevel = .info
        settings.stopVerboseLogging()
        #expect(settings.logLevel == .info)
        AppLog.minimumLevel = .notice
    }
}
