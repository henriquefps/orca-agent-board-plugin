// swift-tools-version: 6.0
import PackageDescription

// agent-board-engine: the board as a process, on Linux and macOS. It runs the shared targets (`AgentBoardCore`,
// `AgentBoardLink` from ../mac), serves the phone (docs/phone.md) and speaks JSON lines over stdio to the Linux app's
// Qt/QML interface (engine/docs/engine-protocol.md).
// `EngineKit` holds everything testable; `agent-board-engine` is the executable.
let package = Package(
    name: "agent-board-engine",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "agent-board-engine", targets: ["agent-board-engine"])],
    dependencies: [
        .package(path: "../mac"),
        // `--serve` (the phone's board): the same swift-nio as OrcaLink's Linux transport.
        .package(url: "https://github.com/apple/swift-nio.git", exact: "2.99.0"),
        // The Android app's notifications: Firebase's RS256 token request (the same swift-crypto as the shared package).
        .package(url: "https://github.com/apple/swift-crypto.git", exact: "4.5.2"),
        // Unused here: OrcaLink's on a Mac only, named so that Package.resolved is the same on both platforms.
        .package(url: "https://github.com/jedisct1/swift-sodium.git", exact: "0.9.1"),
    ],
    targets: [
        .target(
            name: "EngineKit",
            dependencies: [
                .product(name: "AgentBoardCore", package: "mac"),
                .product(name: "AgentBoardLink", package: "mac"),
                .product(name: "OrcaLink", package: "mac"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
                .product(name: "NIOWebSocket", package: "swift-nio"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "CryptoExtras", package: "swift-crypto"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(name: "agent-board-engine", dependencies: ["EngineKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "EngineKitTests",
            dependencies: ["EngineKit", .product(name: "NIOEmbedded", package: "swift-nio")],
            exclude: ["Golden"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
