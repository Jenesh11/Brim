// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Brim",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Brim", targets: ["Brim"]),
        .library(name: "BrimCore", targets: ["BrimCore"]),
    ],
    targets: [
        // Pure, UI-free logic (timer engine, clipboard history, media model, maths).
        // Built in Swift 6 language mode and covered by the test suite.
        .target(
            name: "BrimCore",
            path: "Sources/BrimCore"
        ),
        // The menu-bar app itself: AppKit windows, SwiftUI views and system services.
        .executableTarget(
            name: "Brim",
            dependencies: ["BrimCore"],
            path: "Sources/Brim",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "BrimCoreTests",
            dependencies: ["BrimCore"],
            path: "Tests/BrimCoreTests"
        ),
    ],
    // BrimCore and the tests use Swift 6; the app target opts into Swift 5 mode. Listing
    // both lets older SwiftPM versions (Xcode 16) accept the app target's setting.
    swiftLanguageModes: [.v6, .v5]
)
