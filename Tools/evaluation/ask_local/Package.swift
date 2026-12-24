// swift-tools-version: 6.0
// The app's chat tools, prompts and Ask grading on Linux. `sync.py` copies the sources; see README.md.
import PackageDescription

let packages = "../../../Packages/"
let shared: [Target.Dependency] = [
    .product(name: "KurnCore", package: "KurnCore"), .product(name: "KurnKnowledge", package: "KurnKnowledge"),
    .product(name: "AgentHarness", package: "AgentHarness"),
    .product(name: "KurnProviders", package: "KurnProviders")
]
let package = Package(
    name: "asklocal", platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: packages + "KurnCore"), .package(path: packages + "KurnKnowledge"), .package(path: packages + "AgentHarness"),
        .package(path: packages + "KurnProviders"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")
    ],
    targets: [
        .target(name: "CryptoKit", dependencies: [.product(name: "Crypto", package: "swift-crypto")]),
        .target(name: "AppLog"),
        .target(name: "Kurn", dependencies: shared + ["AppLog", "CryptoKit"]),
        .target(name: "LineModel", dependencies: [.product(name: "AgentHarness", package: "AgentHarness")]),
        .executableTarget(name: "asklocal", dependencies: shared + ["Kurn", "CryptoKit", "LineModel"]),
        .testTarget(name: "LineModelTests", dependencies: ["LineModel", .product(name: "AgentHarness", package: "AgentHarness")])
    ])
