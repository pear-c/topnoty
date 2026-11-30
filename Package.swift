// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TopNoty",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TopNoty", targets: ["TopNoty"]),
        .executable(name: "topnoty-hook", targets: ["topnoty-hook"]),
    ],
    targets: [
        .target(name: "TopNotyCore"),
        .target(name: "NotchShell", dependencies: ["TopNotyCore"]),
        .target(name: "NowPlaying", dependencies: ["TopNotyCore"]),
        .target(name: "Tray", dependencies: ["TopNotyCore"]),
        .target(name: "SystemStats", dependencies: ["TopNotyCore"]),
        .target(name: "ClaudeProtocol"),
        .target(name: "ClaudeBridge", dependencies: ["TopNotyCore", "ClaudeProtocol"]),
        .executableTarget(name: "topnoty-hook", dependencies: ["ClaudeProtocol"]),
        .executableTarget(
            name: "TopNoty",
            dependencies: ["NotchShell", "NowPlaying", "Tray", "ClaudeBridge", "SystemStats"]
        ),
        .executableTarget(name: "NotchShellDemo", dependencies: ["NotchShell"]),

        .testTarget(name: "TopNotyCoreTests", dependencies: ["TopNotyCore"]),
        .testTarget(name: "NotchShellTests", dependencies: ["NotchShell", "TopNotyCore"]),
        .testTarget(name: "NowPlayingTests", dependencies: ["NowPlaying", "TopNotyCore"]),
        .testTarget(name: "TrayTests", dependencies: ["Tray", "TopNotyCore"]),
        .testTarget(name: "SystemStatsTests", dependencies: ["SystemStats", "TopNotyCore"]),
        .testTarget(
            name: "ClaudeBridgeTests",
            dependencies: ["ClaudeBridge", "ClaudeProtocol", "TopNotyCore"]
        ),
        .testTarget(name: "TopNotyTests", dependencies: ["TopNoty"]),
    ]
)
