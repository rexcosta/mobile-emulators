# mobile-emulators

A Swift package that drives mobile emulators from a Mac app or a command-line tool. It starts and stops them, takes screenshots, records the screen, and works with the apps and files on them. It has two products, one for each platform:

- **`AndroidWrapper`** drives Android emulators, with the `adb` and the `emulator` of the Android SDK. Details: [android-emulator](android-emulator/README.md).
- **`SimulatorWrapper`** drives Xcode's simulators, with its `simctl`. Details: [ios-simulator](ios-simulator/README.md).

Each one stands on its own: an app can use one without the other, and needs the tools of that one only.

## Requirements

- macOS 14 or later
- Swift 6.2 or later
- For `AndroidWrapper`: the Android SDK with **Android SDK Platform-Tools** (`adb`) and the **Android Emulator**, and an Android Virtual Device (AVD). Android Studio installs them.
- For `SimulatorWrapper`: Xcode, with a simulator. The Command Line Tools alone don't have `simctl`.

## What it does

| | `AndroidWrapper` | `SimulatorWrapper` |
| --- | --- | --- |
| **Devices** | Emulators, and phones that `adb` sees | Simulators |
| **Start and stop** | Start, reboot, shut down | Boot, reboot, shut down |
| **Screenshots** | PNG | PNG, JPEG, TIFF, BMP, GIF |
| **Recordings** | MP4 | QuickTime, in HEVC or H.264 |
| **Apps** | List, install, uninstall, launch, stop, clear data, open links | List, and find their folders |
| **Files** | List, read, copy and delete them on the device | Plain folders on your Mac, for `FileManager` |
| **Snapshots** | List, save, load, delete | None |

Both work the same way. `Android.client()` and `Simulator.client()` give a client, and its settings have the time limits. Every call throws the product's own error, `Android.Error` or `Simulator.Error`, as a typed throw, with a `message` that an app can show. The clients are protocols, so an app can fake them in its tests.

## Example

```swift
import AndroidWrapper
import Foundation
import SimulatorWrapper

// An Android emulator, by the name of its AVD.
let android = Android.client()
let pixel = try await android.emulators.start("Pixel_9_API_36")
let png = try await android.screen.screenshot(of: pixel)
try png.write(to: URL(filePath: "/tmp/pixel.png"))

// An iPhone simulator, by its name.
let simulators = Simulator.client()
if let phone = try await simulators.devices().last(where: { $0.isAvailable && $0.name == "iPhone 17" }) {
    try await simulators.boot(phone.id)
    try await simulators.waitForHomeScreen(on: phone.id)
    try await simulators.screenshot(of: phone.id, to: URL(filePath: "/tmp/iphone.png"))
}
```

## Use it in a project

Add the package to your `Package.swift`, with the products you need:

```swift
dependencies: [.package(url: "https://github.com/rexcosta/mobile-emulators", branch: "main")],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "AndroidWrapper", package: "mobile-emulators"),
        .product(name: "SimulatorWrapper", package: "mobile-emulators"),
    ]),
]
```

The package has no tagged version yet, so this follows `main`. When a version is tagged, use `from: "<version>"` in place of `branch: "main"`. For a copy on your Mac, use `.package(path: "../mobile-emulators")`.

An app with the App Sandbox can't start `adb`, the emulator or `simctl`.

## Tests

```sh
swift test
```

This runs the tests of both products. If they don't compile because `TestingMacros` isn't found, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of `swift test`: the Command Line Tools alone can't build them. The tests need neither the Android SDK nor a simulator: small programs stand in for the real tools.

Each product also has live tests, which run the real tools, and only when a variable turns them on. Its README says how: [Android](android-emulator/README.md#tests), [iOS](ios-simulator/README.md#tests).
