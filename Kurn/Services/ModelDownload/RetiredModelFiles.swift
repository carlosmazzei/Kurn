//
//  RetiredModelFiles.swift
//  Kurn
//
//  Removes what a model engine the app no longer has left on the device.
//  Nothing lists or reads those files any more, so nobody could reclaim the
//  space from Settings.
//

import Foundation

enum RetiredModelFiles {
    /// sherpa-onnx's diarization models (35 MB), removed because Pyannote
    /// beat them on 7 of 8 files (`docs/pipeline-evaluation.md`, "D4 per file").
    static let directoryNames = ["SherpaOnnx"]
    static let defaultsKeys = ["settings.sherpaOnnxModelsConsented"]

    /// Cheap once done, so it runs at every launch and retries a failed removal.
    static func remove(
        from appSupportDirectory: URL? = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default
    ) {
        defaultsKeys.forEach(defaults.removeObject(forKey:))
        guard let appSupportDirectory else { return }
        for name in directoryNames {
            let directory = appSupportDirectory.appendingPathComponent(name, isDirectory: true)
            guard fileManager.fileExists(atPath: directory.path) else { continue }
            do {
                try fileManager.removeItem(at: directory)
                AppLog.persistence.atNotice.notice("retired model files removed: \(name, privacy: .public)")
            } catch {
                AppLog.persistence.atError.error("retired model files not removed: \(name, privacy: .public) code=\(error.publicLogCode, privacy: .public); retried next launch")
            }
        }
    }
}
