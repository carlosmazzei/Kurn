//
//  AppSettings+DeviceBackup.swift
//  Kurn
//
//  Whether meetings are part of the device's own backups. The choice is saved
//  only once the files carry it, so the switch never shows a protection that
//  is not there.
//

import Foundation
import KurnCore

extension AppSettings {
    func setMeetingsInDeviceBackups(_ included: Bool, scope: DeviceBackupScope = .app) throws {
        do {
            try scope.apply(includesMeetings: included)
        } catch {
            // Some files may already carry the new flag: put the old one back.
            applyDeviceBackupChoice(scope: scope)
            throw AppError.protectedStorageUnavailable(error.localizedDescription)
        }
        meetingsInDeviceBackups = included
    }

    /// Flags what was created or replaced since the last pass. A failure is
    /// logged and retried the next time the app leaves the foreground.
    func applyDeviceBackupChoice(scope: DeviceBackupScope = .app) {
        do {
            try scope.apply(includesMeetings: meetingsInDeviceBackups)
        } catch {
            AppLog.persistence.atError.error(
                "deviceBackup: could not flag every file, will retry code=\(error.publicLogCode, privacy: .public)"
            )
        }
    }
}
