// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QuietSnow",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "QuietSnow", targets: ["QuietSnow"]),
        .executable(name: "SnowLab", targets: ["SnowLab"])
    ],
    targets: [
        .target(name: "SnowCore"),
        .target(name: "SnowRender", dependencies: ["SnowCore"]),
        .target(name: "SnowPet", dependencies: ["SnowCore"]),
        .executableTarget(name: "QuietSnow", dependencies: ["SnowCore", "SnowRender", "SnowPet"]),
        .executableTarget(name: "SnowLab", dependencies: ["SnowCore", "SnowRender", "SnowPet"]),
        .testTarget(name: "SnowCoreTests", dependencies: ["SnowCore"]),
        .testTarget(name: "SnowRenderTests", dependencies: ["SnowCore", "SnowRender"]),
        .testTarget(name: "SnowPetTests", dependencies: ["SnowPet"]),
        .testTarget(name: "QuietSnowTests", dependencies: ["QuietSnow", "SnowCore", "SnowRender", "SnowPet"])
    ],
    swiftLanguageVersions: [.v5]
)
