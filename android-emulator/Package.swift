// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "android-emulator",
    platforms: [.macOS(.v14)],
    products: [.library(name: "AndroidWrapper", targets: ["AndroidWrapper"])],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.3")],
    targets: [
        .target(name: "AndroidWrapper", dependencies: [.product(name: "Subprocess", package: "swift-subprocess")]),
        .testTarget(name: "AndroidWrapperTests", dependencies: ["AndroidWrapper"]),
    ]
)
