// swift-tools-version: 6.0
import PackageDescription

let coreTarget = Target.target(
    name: "VibeCore",
    swiftSettings: [.swiftLanguageMode(.v6)]
)

let coreTestsTarget = Target.testTarget(
    name: "VibeCoreTests",
    dependencies: ["VibeCore"],
    swiftSettings: [.swiftLanguageMode(.v6)]
)

let package = Package(
    name: "VibeCore",
    platforms: [.macOS(.v15)],
    products: [.library(name: "VibeCore", targets: ["VibeCore"])],
    targets: [coreTarget, coreTestsTarget]
)
