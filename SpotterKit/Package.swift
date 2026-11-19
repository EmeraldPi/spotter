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
    ],
    targets: [
        .target(name: "SpotterModels"),
        .target(name: "SpotterNetworking"),
        .target(name: "ESPNClient", dependencies: ["SpotterModels", "SpotterNetworking"]),
        .target(name: "SpotterFeed", dependencies: ["SpotterModels"]),
        .target(name: "Storage", dependencies: ["SpotterModels"]),
        .testTarget(name: "SpotterModelsTests", dependencies: ["SpotterModels"]),
        .testTarget(name: "SpotterNetworkingTests", dependencies: ["SpotterNetworking"]),
        .testTarget(name: "ESPNClientTests", dependencies: ["ESPNClient", "SpotterNetworking"], resources: [.copy("Fixtures")]),
        .testTarget(name: "SpotterFeedTests", dependencies: ["SpotterFeed", "SpotterModels"]),
        .testTarget(name: "StorageTests", dependencies: ["Storage", "SpotterModels"]),
    ],
    swiftLanguageModes: [.v6]
)
