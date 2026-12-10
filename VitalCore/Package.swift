// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VitalCore",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [
        .library(name: "VitalCore", targets: ["VitalCore"]),
        .library(name: "VitalUI", targets: ["VitalUI"]),
    ],
    targets: [
        .target(name: "VitalCore", resources: [.copy("Resources/WellnessPattern.mlmodelc")]),
        .target(name: "VitalUI", dependencies: ["VitalCore"]),
        .testTarget(name: "VitalCoreTests", dependencies: ["VitalCore"]),
    ],
    swiftLanguageModes: [.v6]
)
