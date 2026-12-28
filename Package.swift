// swift-tools-version:6.0
import PackageDescription

// Boro for Mac.
let package = Package(
    name: "Boro",
    platforms: [.macOS(.v14)],
    dependencies: [
        // In-app updates (signed appcast, EdDSA). Pinned so every build uses the same framework.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.0"),
    ],
    targets: [
        .executableTarget(
            name: "Boro",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Boro",
            swiftSettings: [.swiftLanguageMode(.v5)],
            // Sparkle.framework is copied into Contents/Frameworks by build.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(
            name: "boro-hook",
            path: "Sources/BoroHook",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "boro-chrome-host",
            path: "Sources/BoroChromeHost",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "BoroBar",
            path: "Sources/BoroBar",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
