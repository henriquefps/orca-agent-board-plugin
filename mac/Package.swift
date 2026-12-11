// swift-tools-version: 6.0
import PackageDescription

// Agent Board for macOS. `AgentBoardCore` holds everything that can be tested without a window
// (the board rules, the Orca CLI and runtime-socket clients); `AgentBoard` is the SwiftUI app.
// `OrcaLink` is a native client of Orca's pairing protocol (E2EE WebSocket); `agentboard-link` is its probe CLI
// (see docs/orcalink.md). It uses libsodium (swift-sodium's `Clibsodium`) for the NaCl primitives CryptoKit lacks.
let package = Package(
    name: "AgentBoard",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AgentBoard", targets: ["AgentBoard"]),
        .library(name: "AgentBoardCore", targets: ["AgentBoardCore"]),
        .library(name: "OrcaLink", targets: ["OrcaLink"]),
        .executable(name: "agentboard-link", targets: ["agentboard-link"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jedisct1/swift-sodium.git", exact: "0.9.1"),
    ],
    targets: [
        .target(name: "AgentBoardCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "AgentBoard",
            dependencies: ["AgentBoardCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "OrcaLink",
            dependencies: [.product(name: "Clibsodium", package: "swift-sodium")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "agentboard-link",
            dependencies: ["OrcaLink", "AgentBoardCore"],
            path: "Sources/OrcaLinkProbe",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "OrcaLinkTests",
            dependencies: ["OrcaLink"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "AgentBoardCoreTests",
            dependencies: ["AgentBoardCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "AgentBoardAppTests",
            dependencies: ["AgentBoard"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
