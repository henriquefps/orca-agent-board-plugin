// swift-tools-version: 6.0
import PackageDescription

// Orca Agents for macOS. `AgentBoardCore` holds everything that can be tested without a window
// (the board rules, the Orca CLI and runtime-socket clients); `AgentBoard` is the SwiftUI app.
// `OrcaLink` is a native client of Orca's pairing protocol (E2EE WebSocket); `agentboard-link` is its probe CLI
// (see docs/orcalink.md). `AgentBoardLink` is the board's connection layer on top of it: one long-lived OrcaLink per
// paired host, reads shaped like the CLI's, and the per-host fallback rules. It uses libsodium (swift-sodium's `Clibsodium`) for the NaCl primitives CryptoKit lacks.
// Linux builds the shared core and the OrcaLink targets (docs/linux.md); the app stays macOS-only.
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

// The OrcaLink targets build on both. On Linux, swift-crypto stands in for CryptoKit, SwiftNIO carries the WebSocket,
// the system libsodium, zlib and libsecret come in through pkg-config (`Sources/CSodium`, `Sources/CZlib`,
// `Sources/CLibSecret`).
// Every dependency is declared on both platforms so the one Package.resolved stays the same on both; each platform
// only builds the products it uses.
products += [
        .library(name: "OrcaLink", targets: ["OrcaLink"]),
        .library(name: "AgentBoardLink", targets: ["AgentBoardLink"]),
        .executable(name: "agentboard-link", targets: ["agentboard-link"]),
]
dependencies += [
        .package(url: "https://github.com/jedisct1/swift-sodium.git", exact: "0.9.1"),
        .package(url: "https://github.com/apple/swift-crypto.git", exact: "4.5.2"),
        .package(url: "https://github.com/apple/swift-nio.git", exact: "2.99.0"),
]
#if os(macOS)
let orcaLinkDependencies: [Target.Dependency] = [.product(name: "Clibsodium", package: "swift-sodium")]
let agentBoardLinkDependencies: [Target.Dependency] = ["AgentBoardCore", "OrcaLink"]
#else
let orcaLinkDependencies: [Target.Dependency] = [
        "CSodium", "CLibSecret", "CZlib",
        .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOPosix", package: "swift-nio"),
        .product(name: "NIOHTTP1", package: "swift-nio"),
        .product(name: "NIOWebSocket", package: "swift-nio"),
]
let agentBoardLinkDependencies: [Target.Dependency] = ["AgentBoardCore", "OrcaLink", .product(name: "Crypto", package: "swift-crypto")]
targets += [
        .systemLibrary(name: "CSodium", pkgConfig: "libsodium", providers: [.apt(["libsodium-dev"])]),
        .systemLibrary(name: "CZlib", pkgConfig: "zlib", providers: [.apt(["zlib1g-dev"])]),
        .systemLibrary(name: "CLibSecret", pkgConfig: "libsecret-1", providers: [.apt(["libsecret-1-dev"])]),
]
#endif
targets += [
        .target(
            name: "AgentBoardLink",
            dependencies: agentBoardLinkDependencies,
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "OrcaLink",
            dependencies: orcaLinkDependencies,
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
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "AgentBoardLinkTests",
            dependencies: ["AgentBoardLink", "AgentBoardCore", "OrcaLink"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
]

#if os(macOS)
products += [.executable(name: "AgentBoard", targets: ["AgentBoard"])]
targets += [
        .executableTarget(
            name: "AgentBoard",
            dependencies: ["AgentBoardCore", "AgentBoardLink"],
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
