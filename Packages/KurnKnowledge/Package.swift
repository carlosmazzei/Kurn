// swift-tools-version: 6.0
//
//  Package.swift
//  KurnKnowledge
//
//  The Knowledge Engine's pure logic, split out of KurnCore so it builds and
//  tests on its own with `swift test` on Linux, without Xcode or a simulator:
//  the closed vocabularies, extraction contract, evidence validation, temporal
//  reducer, lifecycle machines, wiki/timeline/graph/community projections,
//  search ranking, inference, review hints and the processing policy. It
//  depends only on KurnCore (for `TranscriptSegment`, `HybridSearchRanking`
//  and `ChatSourceScope`); KurnCore never depends on it back.
//  `KnowledgeFailureReason` stays in KurnCore because `AppError` reads it.
//  See CLAUDE.md, "Knowledge Engine decisions".
//
//  Platform floors match KurnCore's, for the same reason.
//

import PackageDescription

let package = Package(
    name: "KurnKnowledge",
    platforms: [.iOS(.v16), .macOS(.v13), .watchOS(.v10)],
    products: [
        .library(name: "KurnKnowledge", targets: ["KurnKnowledge"])
    ],
    dependencies: [
        .package(path: "../KurnCore")
    ],
    targets: [
        .target(
            name: "KurnKnowledge",
            dependencies: [.product(name: "KurnCore", package: "KurnCore")],
            path: "Sources/KurnKnowledge"
        ),
        .testTarget(
            name: "KurnKnowledgeTests",
            dependencies: ["KurnKnowledge", .product(name: "KurnCore", package: "KurnCore")],
            path: "Tests/KurnKnowledgeTests",
            resources: [.copy("Fixtures")]
        )
    ]
)
