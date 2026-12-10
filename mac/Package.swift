// swift-tools-version: 6.0
import PackageDescription

// Agent Board for macOS. `AgentBoardCore` holds everything that can be tested without a window
// (the board rules, the Orca CLI and runtime-socket clients); `AgentBoard` is the SwiftUI app.
let package = Package(
    name: "AgentBoard",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AgentBoard", targets: ["AgentBoard"]),
        .library(name: "AgentBoardCore", targets: ["AgentBoardCore"]),
    ],
    targets: [
        .target(name: "AgentBoardCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "AgentBoard",
            dependencies: ["AgentBoardCore"],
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
