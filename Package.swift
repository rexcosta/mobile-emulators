// swift-tools-version: 6.2
import PackageDescription

// SwiftPM reads only the Package.swift at the top of a repository. This one offers the package in android-emulator, so
// that an app can add it by the repository's URL. The folder has a Package.swift of its own too, to work on it alone.
let package = Package(
    name: "mobile-emulators",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AndroidWrapper", targets: ["AndroidWrapper"]),
    ],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.3")],
    targets: [
        .target(
            name: "AndroidWrapper", dependencies: [.product(name: "Subprocess", package: "swift-subprocess")],
            path: "android-emulator/Sources/AndroidWrapper"
        ),
        .testTarget(
            name: "AndroidWrapperTests", dependencies: ["AndroidWrapper"], path: "android-emulator/Tests/AndroidWrapperTests"
        ),
    ]
)
