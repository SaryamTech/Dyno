// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Dyno",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Dyno", targets: ["Dyno"]), .executable(name: "DynoMediaHost", targets: ["DynoMediaHost"])],
    targets: [
        .target(name: "DynoCore"),
        .executableTarget(name: "DynoMediaHost", dependencies: ["DynoCore"]),
        .executableTarget(name: "Dyno", dependencies: ["DynoCore"], resources: [.copy("Resources/PrivacyInfo.xcprivacy"), .copy("Resources/extension-runtime.js")]),
        .testTarget(name: "DynoCoreTests", dependencies: ["DynoCore"])
    ],
    swiftLanguageModes: [.v5]
)
