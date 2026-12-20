// swift-tools-version: 6.0
//
//  Package.swift
//  KurnProviders
//
//  The provider layer's pure logic, split out of the app so it builds and
//  tests with `swift test` on Linux: per-model context budgets, model-list
//  response decoding, list-price cost estimates, the decoding of cloud
//  transcription and speech responses, and HTTP header/body helpers. The
//  vendor clients themselves stay in the app (`Kurn/Providers/`), because
//  they need URLSession delegate streaming, os.Logger, the Network framework
//  and FoundationModels. Depends on KurnCore and AgentHarness; neither depends
//  on it. See CLAUDE.md, "Providers".
//
//  Platform floors match the packages it builds on.
//

import PackageDescription

let package = Package(
    name: "KurnProviders",
    platforms: [.iOS(.v16), .macOS(.v13), .watchOS(.v10)],
    products: [
        .library(name: "KurnProviders", targets: ["KurnProviders"])
    ],
    dependencies: [
        .package(path: "../KurnCore"),
        .package(path: "../AgentHarness")
    ],
    targets: [
        .target(
            name: "KurnProviders",
            dependencies: [
                .product(name: "KurnCore", package: "KurnCore"),
                .product(name: "AgentHarness", package: "AgentHarness")
            ],
            path: "Sources/KurnProviders"
        ),
        .testTarget(
            name: "KurnProvidersTests",
            dependencies: [
                "KurnProviders",
                .product(name: "KurnCore", package: "KurnCore"),
                .product(name: "AgentHarness", package: "AgentHarness")
            ],
            path: "Tests/KurnProvidersTests"
        )
    ]
)
