//
//  DeviceBackupScopeTests.swift
//  KurnTests
//
//  What a device backup takes: meetings follow the person's choice, derived
//  and second copies never go, and a choice that could not be applied is not
//  saved. Every test works in a directory of its own.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct DeviceBackupScopeTests {
    private func makeScope() throws -> DeviceBackupScope {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("backup-scope-\(UUID().uuidString)", isDirectory: true)
        let scope = DeviceBackupScope(
            documents: root.appendingPathComponent("Documents", isDirectory: true),
            appSupport: root.appendingPathComponent("Application Support", isDirectory: true)
        )
        try fm.createDirectory(at: scope.appSupport, withIntermediateDirectories: true)
        for url in scope.meetingItems + scope.alwaysExcludedItems {
            if url.hasDirectoryPath {
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
            } else {
                try Data("x".utf8).write(to: url)
            }
        }
        return scope
    }

    private func isExcluded(_ url: URL) throws -> Bool {
        var fresh = URL(fileURLWithPath: url.path)
        fresh.removeAllCachedResourceValues()
        return try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup ?? false
    }

    private func makeSettings() throws -> AppSettings {
        AppSettings(defaults: try #require(UserDefaults(suiteName: "backup-scope-\(UUID().uuidString)")))
    }

    @Test func meetingsAreIncludedByDefaultAndCopiesNeverAre() throws {
        let scope = try makeScope()
        let settings = try makeSettings()
        #expect(settings.meetingsInDeviceBackups)
        settings.applyDeviceBackupChoice(scope: scope)
        for url in scope.meetingItems { #expect(try !isExcluded(url)) }
        for url in scope.alwaysExcludedItems { #expect(try isExcluded(url)) }
    }

    @Test func leavingMeetingsOutCoversAudioAndStoreAndCanBeUndone() throws {
        let scope = try makeScope()
        let settings = try makeSettings()
        try settings.setMeetingsInDeviceBackups(false, scope: scope)
        #expect(!settings.meetingsInDeviceBackups)
        for url in scope.meetingItems + scope.alwaysExcludedItems { #expect(try isExcluded(url)) }

        try settings.setMeetingsInDeviceBackups(true, scope: scope)
        #expect(settings.meetingsInDeviceBackups)
        for url in scope.meetingItems { #expect(try !isExcluded(url)) }
        for url in scope.alwaysExcludedItems { #expect(try isExcluded(url)) }
    }

    @Test func theChoiceSurvivesARelaunch() throws {
        let defaults = try #require(UserDefaults(suiteName: "backup-scope-\(UUID().uuidString)"))
        try AppSettings(defaults: defaults).setMeetingsInDeviceBackups(false, scope: makeScope())
        #expect(!AppSettings(defaults: defaults).meetingsInDeviceBackups)
    }

    /// A restore or a fresh start writes new store files, which carry no flag.
    @Test func aReplacedStoreFileIsFlaggedAgainOnTheNextPass() throws {
        let scope = try makeScope()
        let settings = try makeSettings()
        try settings.setMeetingsInDeviceBackups(false, scope: scope)
        let store = scope.appSupport.appendingPathComponent(ModelStoreProtection.baseName)
        try FileManager.default.removeItem(at: store)
        try Data("new".utf8).write(to: store)
        #expect(try !isExcluded(store))

        settings.applyDeviceBackupChoice(scope: scope)
        #expect(try isExcluded(store))
    }

    @Test func nothingToFlagYetIsNotAFailure() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let settings = try makeSettings()
        try settings.setMeetingsInDeviceBackups(false, scope: DeviceBackupScope(documents: root, appSupport: root))
        #expect(!settings.meetingsInDeviceBackups)
    }

    @Test func aChoiceThatCannotBeAppliedIsRolledBackAndNotSaved() throws {
        var scope = try makeScope()
        let write = scope.setExcluded
        let store = scope.appSupport.appendingPathComponent(ModelStoreProtection.baseName)
        scope.setExcluded = { excluded, url in
            if excluded, url.lastPathComponent == ModelStoreProtection.baseName { throw CocoaError(.fileWriteNoPermission) }
            try write(excluded, url)
        }
        let settings = try makeSettings()
        #expect(throws: AppError.self) { try settings.setMeetingsInDeviceBackups(false, scope: scope) }
        #expect(settings.meetingsInDeviceBackups)
        for url in scope.meetingItems { #expect(try !isExcluded(url)) }
        #expect(try !isExcluded(store))
    }
}
