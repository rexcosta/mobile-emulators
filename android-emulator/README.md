# android-emulator

A Swift package that drives Android emulators from a Mac app or a command-line tool. It starts and stops emulators, takes screenshots, records the screen, copies files, installs and opens apps, and works with snapshots. Everything but starting, stopping and snapshots works on phones too.

It runs the `adb` and the `emulator` of the Android SDK that is on the Mac. Each area is a small protocol, so an app can fake the one it uses.

## Requirements

- macOS 14 or later
- Swift 6.2 or later
- The Android SDK with **Android SDK Platform-Tools** (`adb`) and the **Android Emulator**. Android Studio installs both: Settings > Languages & Frameworks > Android SDK > SDK Tools. `adb` can also come from Homebrew: `brew install android-platform-tools`.
- An Android Virtual Device (AVD), from Android Studio's Device Manager
- Emulators and phones with Android 7 or later

## Example

```swift
import AndroidWrapper
import Foundation

let android = Android.client()
do {
    let pixel = try await android.emulators.start("Pixel_9_API_36")
    let png = try await android.screen.screenshot(of: pixel)
    print("Screenshot: \(png.count) bytes")

    let recording = try await android.screen.startRecording(of: pixel, to: URL(filePath: "/tmp/demo.mp4"))
    try await android.apps.open(URL(string: "myapp://settings")!, on: pixel)
    try await recording.stop()

    for entry in try await android.files.list("/sdcard/Download", on: pixel) {
        print(entry.kind == .folder ? "\(entry.name)/" : entry.name)
    }
    try await android.emulators.shutDown(pixel)
} catch {
    // `error` is an Android.Error.
    print(error.isSetupProblem ? "Install Android Studio first" : error.message)
}
```

## What it does

- **Tools:** `tools` says where `adb` and the emulator are. An app started from the Finder doesn't get the shell's `PATH`, so the SDK is looked for in `ANDROID_HOME`, then `ANDROID_SDK_ROOT`, then `~/Library/Android/sdk`, then `/Library/Android/sdk`. When only one of the last two has both tools, it goes first.
- **Devices:** `list` gives every emulator and phone that adb sees, ready or not. `info` reads the Android version and the model. `waitUntilBooted`, `reboot` and `enableRoot` return when the device is ready again. Images with Google Play, and most phones, refuse root: `rootRefused`. An emulator's serial, such as `emulator-5554`, is only its port, and the next emulator can get the same one. So a call with a `Device` that you kept checks that the emulator at that port still runs the same AVD, and throws `notFound` if it doesn't. An emulator that is busy gets the `timeout` below to answer. After that, the call throws `notReady` or `timedOut`: it could be another emulator that is starting.
- **Emulators:** `list` gives the AVDs on this Mac, each with the emulator that runs it. `start` returns when Android has started. The emulator keeps running when the call is cancelled or runs out of time, and after the app quits: another `start` finds it. `shutDown` waits until it's gone. `snapshots`, `saveSnapshot`, `loadSnapshot` and `deleteSnapshot` work with the AVD's snapshots.
- **Screen:** `screenshot` gives a PNG. `startRecording` gives a `Recording`, and its `stop()` copies the video to your Mac and deletes it from the device. Keep the recording until then: when nothing holds it any more, or the app quits, it ends without a copy. If an app quits or crashes while it records, its video stays on the device, and the next `startRecording` there from the same Mac deletes it. Before Android 14, a recording ends after 3 minutes.
- **Files:** `list`, `read`, `pull`, `push`, `makeFolder` and `delete`, with full paths such as `/sdcard/Download`. A path can have any character. As with `cp`, a copy to a folder that exists goes inside it. Without root, some folders throw `permissionDenied`.
- **Apps:** `list`, `install`, `uninstall`, `launch`, `forceStop`, `clearData`, and `open` for links. When Android refuses an install, the error carries its code, such as `INSTALL_FAILED_VERSION_DOWNGRADE`.
- **Errors:** every call throws an `Android.Error`, as a typed throw. Its `message` has words an app can show, and `isSetupProblem` says whether the Android tools are missing.

### Settings

`Android.client(settings:)` takes the time limits, in seconds. Start from `.defaults` and change only what you need:

```swift
var settings = Android.Settings.defaults
settings.bootTimeout = 10 * 60   // for a slow Mac
let android = Android.client(settings: settings)
```

- `timeout` (30 seconds): each quick command, such as listing devices or taking a screenshot.
- `bootTimeout` (5 minutes): `start`, `waitUntilBooted`, `reboot` and `loadSnapshot`.
- `longTimeout` (10 minutes): copies, reading and deleting files, installing and uninstalling, saving and deleting snapshots, and `shutDown`.

A time under 1 second, or NaN, becomes 1 second, and `.infinity` means no limit. A call that runs out of time throws `timedOut`.

## Testing your own code

Pass your code the area it needs, such as `any Android.ScreenClient`, and in its tests pass a fake that conforms to that one protocol. The models have public initializers, so a fake can make them:

```swift
struct FakeApps: Android.AppsClient {
    var installed: [String]

    func list(on device: Android.Device, includingSystem: Bool) async throws(Android.Error) -> [String] { installed }

    // …and the protocol's other methods.
}
```

## Use it in a project

This is the `AndroidWrapper` product of the `mobile-emulators` package. The [main README](../README.md#use-it-in-a-project) says how to add it to your `Package.swift`.

An app with the App Sandbox can't start `adb` or the emulator.

## Tests

```sh
swift test
```

If the tests don't compile because `TestingMacros` isn't found, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of `swift test`: the Command Line Tools alone can't build them. The tests need neither the Android SDK nor a device: small programs stand in for them.

The live tests run against a real emulator, and only when `ANDROID_WRAPPER_LIVE_AVD` names an AVD:

```sh
ANDROID_WRAPPER_LIVE_AVD=Pixel_9_API_36 swift test --filter LiveTests
```

They start the AVD, open its Settings app, make and delete files and a snapshot, try to turn on root, reboot it, and stop it. Use an AVD that you made for this.
