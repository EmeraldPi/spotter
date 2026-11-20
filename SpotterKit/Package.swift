// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SpotterKit",
    platforms: [.iOS(.v26), .tvOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "SpotterModels", targets: ["SpotterModels"]),
        .library(name: "SpotterNetworking", targets: ["SpotterNetworking"]),
        .library(name: "ESPNClient", targets: ["ESPNClient"]),
        .library(name: "SpotterFeed", targets: ["SpotterFeed"]),
        .library(name: "Storage", targets: ["Storage"]),
        .library(name: "IPTVKit", targets: ["IPTVKit"]),
        .library(name: "Matching", targets: ["Matching"]),
        .library(name: "Playback", targets: ["Playback"]),
    ],
    dependencies: [
        .package(url: "https://github.com/superuser404notfound/AetherEngine", exact: "7.70.0"),
    ],
    targets: [
        .target(name: "SpotterModels"),
        .target(name: "SpotterNetworking"),
        .target(name: "ESPNClient", dependencies: ["SpotterModels", "SpotterNetworking"]),
        .target(name: "SpotterFeed", dependencies: ["SpotterModels"]),
        .target(name: "Storage", dependencies: ["SpotterModels"]),
        .target(name: "IPTVKit", dependencies: ["SpotterModels", "SpotterNetworking"], linkerSettings: [.linkedLibrary("z")]),
        .target(name: "Matching", dependencies: ["SpotterModels", "IPTVKit"], resources: [.process("Resources")]),
        .target(
            name: "Playback",
            dependencies: ["SpotterModels", .product(name: "AetherEngine", package: "AetherEngine")]),
        .testTarget(name: "SpotterModelsTests", dependencies: ["SpotterModels"]),
        .testTarget(name: "SpotterNetworkingTests", dependencies: ["SpotterNetworking"]),
        .testTarget(name: "ESPNClientTests", dependencies: ["ESPNClient", "SpotterNetworking"], resources: [.copy("Fixtures")]),
        .testTarget(name: "SpotterFeedTests", dependencies: ["SpotterFeed", "SpotterModels"]),
        .testTarget(name: "StorageTests", dependencies: ["Storage", "SpotterModels"]),
        .testTarget(name: "IPTVKitTests", dependencies: ["IPTVKit", "SpotterModels"], resources: [.copy("Fixtures")]),
        .testTarget(name: "MatchingTests", dependencies: ["Matching", "SpotterModels", "ESPNClient"]),
        .testTarget(
            name: "PlaybackTests",
            dependencies: ["Playback", "SpotterModels", .product(name: "AetherEngine", package: "AetherEngine")]),
    ],
    swiftLanguageModes: [.v6]
)
