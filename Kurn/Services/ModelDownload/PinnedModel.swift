//
//  PinnedModel.swift
//  Kurn
//
//  FluidAudio checks a downloaded file's size, not its content. For the models
//  most people use, the app also fixes the revision they come from and checks
//  every file's SHA-256 before anything opens them, as it does for Whisper.
//
//  The load after that is local on purpose: FluidAudio's own "download and
//  load" deletes and fetches a model again when it does not open, and those
//  new files would never be checked.
//

import Foundation
import KurnCore

struct PinnedModel: Sendable, Equatable {
    let repository: String
    let revision: String
    /// SHA-256 by path inside the model's folder.
    let files: [String: String]

    /// The files that are missing or are not the pinned ones, sorted.
    func mismatches(in directory: URL) throws -> [String] {
        try files.filter { path, expected in
            try Task.checkCancellation()
            guard let actual = try? PipelineDigest.sha256Hex(ofFileAt: directory.appendingPathComponent(path)) else {
                return true
            }
            return actual != expected
        }.keys.sorted()
    }

    /// Runs `download`, checks what it left in `directory`, and only then
    /// `load`. A model with a wrong file is removed whole, so it neither reads
    /// as installed nor is taken for finished by the next download; the ones
    /// that did match stay and are not fetched again.
    func install(
        in directory: URL,
        download: () async throws -> Void,
        load: () async throws -> Void
    ) async throws {
        try await download()
        let wrong = try mismatches(in: directory)
        guard wrong.isEmpty else {
            for name in Set(wrong.compactMap { $0.split(separator: "/").first.map(String.init) }) {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
            AppLog.transcription.atError.error(
                "pinnedModel: \(wrong.count, privacy: .public) of \(files.count, privacy: .public) files did not match their digest, removed repository=\(repository, privacy: .public)"
            )
            throw AppError.modelDownloadFailed("downloaded file did not match its published checksum")
        }
        try Task.checkCancellation()
        try await load()
    }
}
