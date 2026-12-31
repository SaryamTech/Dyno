// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Dyno",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Dyno", targets: ["Dyno"]),
        .executable(name: "DynoMCP", targets: ["DynoMCP"]),
        .executable(name: "DynoShortcutGuard", targets: ["DynoShortcutGuard"])
    ],
    targets: [
        .target(name: "DynoCore"),
        .executableTarget(name: "DynoMCP", dependencies: ["DynoCore"]),
        .executableTarget(name: "DynoShortcutGuard", dependencies: ["DynoCore"]),
        .executableTarget(name: "Dyno", dependencies: ["DynoCore"], resources: [.copy("Resources/PrivacyInfo.xcprivacy")]),
        .testTarget(name: "DynoCoreTests", dependencies: ["DynoCore"])
    ],
    swiftLanguageModes: [.v5]
)
