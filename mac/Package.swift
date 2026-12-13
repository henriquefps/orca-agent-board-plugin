// swift-tools-version: 6.0
import PackageDescription

// Agent Board for macOS. `AgentBoardCore` holds everything that can be tested without a window
// (the board rules, the Orca CLI and runtime-socket clients); `AgentBoard` is the SwiftUI app.
// `OrcaLink` is a native client of Orca's pairing protocol (E2EE WebSocket); `agentboard-link` is its probe CLI
// (see docs/orcalink.md). `AgentBoardLink` is the board's connection layer on top of it: one long-lived OrcaLink per
// paired host, reads shaped like the CLI's, and the per-host fallback rules. It uses libsodium (swift-sodium's `Clibsodium`) for the NaCl primitives CryptoKit lacks.
// Linux builds only the shared core (docs/linux.md); the Apple-only targets stay macOS-only.
var products: [Product] = [.library(name: "AgentBoardCore", targets: ["AgentBoardCore"])]
var dependencies: [Package.Dependency] = []
var targets: [Target] = [
        .target(name: "AgentBoardCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "AgentBoardCoreTests",
            dependencies: ["AgentBoardCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
]

#if os(macOS)
products += [
        .executable(name: "AgentBoard", targets: ["AgentBoard"]),
        .library(name: "OrcaLink", targets: ["OrcaLink"]),
        .library(name: "AgentBoardLink", targets: ["AgentBoardLink"]),
        .executable(name: "agentboard-link", targets: ["agentboard-link"]),
]
dependencies += [
        .package(url: "https://github.com/jedisct1/swift-sodium.git", exact: "0.9.1"),
]
targets += [
        .executableTarget(
            name: "AgentBoard",
            dependencies: ["AgentBoardCore", "AgentBoardLink"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "AgentBoardLink",
            dependencies: ["AgentBoardCore", "OrcaLink"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "OrcaLink",
            dependencies: [.product(name: "Clibsodium", package: "swift-sodium")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "agentboard-link",
            dependencies: ["OrcaLink", "AgentBoardCore", "AgentBoardLink"],
            path: "Sources/OrcaLinkProbe",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "OrcaLinkTests",
            dependencies: ["OrcaLink"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "AgentBoardLinkTests",
            dependencies: ["AgentBoardLink", "AgentBoardCore", "OrcaLink"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "AgentBoardAppTests",
            dependencies: ["AgentBoard", "AgentBoardCore", "AgentBoardLink"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
]
#endif

let package = Package(
    name: "AgentBoard",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: products,
    dependencies: dependencies,
    targets: targets
)
