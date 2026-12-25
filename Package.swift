// swift-tools-version:6.0
import PackageDescription

// One module per stream. Every module depends only on CleanKit's
// contracts; the app and `clm` wire the real implementations together.
let package = Package(
    name: "clmfm",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "CleanKit", targets: ["CleanKit"]),
        .executable(name: "clm", targets: ["clm"]),
        .executable(name: "ClmApp", targets: ["ClmApp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
        .package(url: "https://github.com/dduan/TOMLDecoder", from: "0.4.5"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
        .package(url: "https://github.com/PostHog/posthog-ios", exact: "4.5.12"),
    ],
    targets: [
        // A, B: scanning and rules
        .target(name: "CleanKit", dependencies: [.product(name: "TOMLDecoder", package: "TOMLDecoder")]),
        // C: Trash, journal, undo, protected paths
        .target(name: "CleanExec", dependencies: ["CleanKit"]),
        // D: installed apps, leftovers
        .target(name: "Uninstall", dependencies: ["CleanKit"]),
        // E: Homebrew catalog, groups, installs
        .target(name: "BrewKit", dependencies: ["CleanKit"]),
        // F: the SwiftUI app
        .executableTarget(
            name: "ClmApp",
            // Only the app updates itself and sends usage counts; `clm` and the engines never do.
            dependencies: [
                "CleanKit", "CleanExec", "Uninstall", "BrewKit",
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "PostHog", package: "posthog-ios"),
            ],
            // In the binary, not a resource bundle: a bare `swift run` still shows LightMac's icon.
            // Localization holds the string catalog (Localizable.xcstrings, its own folder so the icon
            // keeps its single embed rule); `scripts/release` copies the compiled .lproj folders into
            // the .app, and L10n resolves main bundle first, then this one.
            resources: [.embedInCode("Resources/AppIcon.png"), .embedInCode("Resources/PlushFur.png"), .process("Localization"), .process("PrivacyInfo.xcprivacy")]
        ),
        .executableTarget(
            name: "clm",
            dependencies: [
                "CleanKit", "CleanExec", "Uninstall", "BrewKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .testTarget(
            name: "CleanKitTests",
            dependencies: ["CleanKit", .product(name: "TOMLDecoder", package: "TOMLDecoder")]
        ),
        // Runs the built `clm` binary; depending on it makes `swift test` build a fresh one first.
        .testTarget(name: "ClmCLITests", dependencies: ["clm", "CleanKit"]),
        .testTarget(name: "CleanExecTests", dependencies: ["CleanExec", "CleanKit"]),
        .testTarget(name: "UninstallTests", dependencies: ["Uninstall", "CleanKit"]),
        .testTarget(name: "BrewKitTests", dependencies: ["BrewKit", "CleanKit"]),
        .testTarget(name: "ClmAppTests", dependencies: ["ClmApp", "CleanKit"]),
    ]
)
