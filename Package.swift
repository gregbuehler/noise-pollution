// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NoisePollution",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "NoisePollution",
            path: "Sources/NoisePollution",
            swiftSettings: [
                // The audio render path deliberately shares primitive state across
                // threads (see AudioParameters); v5 mode keeps that pragmatic.
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
