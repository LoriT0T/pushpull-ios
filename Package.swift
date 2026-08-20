// swift-tools-version:5.9
import PackageDescription

// Lets the platform-independent half of the app (model + advance logic) build and
// run on macOS with no Xcode and no iOS SDK. XCTest needs a full Xcode install, so
// the checks are a plain executable instead:  swift run CoreChecks
let package = Package(
    name: "PushPullCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "PushPullCore", targets: ["PushPullCore"]),
        .executable(name: "CoreChecks", targets: ["CoreChecks"])
    ],
    targets: [
        .target(
            name: "PushPullCore",
            path: "Sources/Shared",
            exclude: ["WorkoutEngine.swift", "WorkoutAttributes.swift", "WorkoutIntents.swift"]
        ),
        .executableTarget(
            name: "CoreChecks",
            dependencies: ["PushPullCore"],
            path: "Sources/CoreChecks"
        )
    ]
)
