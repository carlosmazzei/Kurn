//
//  ModelCatalogUpdater+Settings.swift
//  Kurn
//
//  Whether the catalog check may run, read from `AppSettings`. The updater in
//  Providers/ takes it as a closure and never names the Settings layer.
//

import Foundation
import KurnCore

extension ModelCatalogUpdater {
    /// The selected summary/chat provider is a cloud vendor the person has given a key to.
    static func usesCloud(_ settings: AppSettings) -> Bool {
        let provider = settings.aiProvider
        return provider.kind != .appleOnDevice && settings.credentials.isUsable(provider)
    }
}
