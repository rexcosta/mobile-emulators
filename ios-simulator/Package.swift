// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ios-simulator",
    platforms: [.macOS(.v14)],
    products: [.library(name: "SimulatorWrapper", targets: ["SimulatorWrapper"])],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.3")],
    targets: [
        .target(name: "SimulatorWrapper", dependencies: [.product(name: "Subprocess", package: "swift-subprocess")]),
        .testTarget(name: "SimulatorWrapperTests", dependencies: ["SimulatorWrapper"]),
    ]
)
