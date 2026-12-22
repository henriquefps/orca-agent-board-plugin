// swift-tools-version: 6.0
import PackageDescription

// agent-board-engine: the Linux board as a process. It runs the shared targets (`AgentBoardCore`, `AgentBoardLink`
// from ../../mac) and speaks JSON lines over stdio to the Qt/QML interface (linux/docs/engine-protocol.md).
// `EngineKit` holds everything testable; `agent-board-engine` is the executable.
let package = Package(
    name: "agent-board-engine",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "agent-board-engine", targets: ["agent-board-engine"])],
    dependencies: [
        .package(path: "../../mac"),
        // `--serve` (the phone's board): the same swift-nio as OrcaLink's Linux transport.
        .package(url: "https://github.com/apple/swift-nio.git", exact: "2.99.0"),
        // The Android app's notifications: Firebase's RS256 token request (the same swift-crypto as the shared package).
        .package(url: "https://github.com/apple/swift-crypto.git", exact: "4.5.2"),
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
