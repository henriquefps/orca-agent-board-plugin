// swift-tools-version: 6.0
import PackageDescription

// agent-board-engine: the Linux board as a process. It runs the shared targets (`AgentBoardCore`, `AgentBoardLink`
// from ../../mac) and speaks JSON lines over stdio to the Qt/QML interface (linux/docs/engine-protocol.md).
// `EngineKit` holds everything testable; `agent-board-engine` is the executable.
let package = Package(
    name: "agent-board-engine",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "agent-board-engine", targets: ["agent-board-engine"])],
    dependencies: [.package(path: "../../mac")],
    targets: [
        .target(
            name: "EngineKit",
            dependencies: [
                .product(name: "AgentBoardCore", package: "mac"),
                .product(name: "AgentBoardLink", package: "mac"),
                .product(name: "OrcaLink", package: "mac"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(name: "agent-board-engine", dependencies: ["EngineKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "EngineKitTests",
            dependencies: ["EngineKit"],
            exclude: ["Golden"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
