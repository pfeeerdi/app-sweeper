// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    // Finds an app's leftovers. Plain Foundation, so its tests also run on Linux.
    .target(name: "SweeperCore"),
    .testTarget(name: "SweeperCoreTests", dependencies: ["SweeperCore"]),
]

#if os(macOS)
targets.append(.executableTarget(name: "AppSweeper", dependencies: ["SweeperCore"]))
#endif

let package = Package(
    name: "app-sweeper",
    platforms: [.macOS(.v13)],
    targets: targets,
    swiftLanguageVersions: [.v5]
)
