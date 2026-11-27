// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MiniPlayer",
    platforms: [
        .macOS("14.2")
    ],
    products: [
        .executable(name: "MiniPlayer", targets: ["MiniPlayer"])
    ],
    targets: [
        .executableTarget(
            name: "MiniPlayer",
            path: "Sources/MiniPlayer",
            swiftSettings: [
                .swiftLanguageMode(.v5),
                .define("DEBUG", .when(configuration: .debug))
            ]
        )
    ]
)
