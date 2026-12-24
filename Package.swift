// swift-tools-version: 6.2
import PackageDescription

// SwiftPM reads only the Package.swift at the top of a repository. This one offers both packages, so that an app can add
// them by the repository's URL. Each folder has a Package.swift of its own too, to work on that package alone.
let package = Package(
    name: "mobile-emulators",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AndroidWrapper", targets: ["AndroidWrapper"]),
        .library(name: "SimulatorWrapper", targets: ["SimulatorWrapper"]),
    ],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.3")],
    targets: [
        .target(
            name: "AndroidWrapper", dependencies: [.product(name: "Subprocess", package: "swift-subprocess")],
            path: "android-emulator/Sources/AndroidWrapper"
        ),
        .target(
            name: "SimulatorWrapper", dependencies: [.product(name: "Subprocess", package: "swift-subprocess")],
            path: "ios-simulator/Sources/SimulatorWrapper"
        ),
        .testTarget(
            name: "AndroidWrapperTests", dependencies: ["AndroidWrapper"], path: "android-emulator/Tests/AndroidWrapperTests"
        ),
        .testTarget(
            name: "SimulatorWrapperTests", dependencies: ["SimulatorWrapper"], path: "ios-simulator/Tests/SimulatorWrapperTests"
        ),
    ]
)
