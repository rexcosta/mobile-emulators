# ios-simulator

A Swift package that drives Xcode's simulators from a Mac app or a command-line tool. It lists, boots, shuts down and reboots them, takes screenshots, records the screen, and finds the files of each device and app on your Mac.

It runs the `simctl` of the Xcode that is on the Mac. The client is a protocol, so an app can fake it.

## Requirements

- macOS 14 or later
- Swift 6.2 or later
- Xcode, with a simulator: Xcode > Settings > Components. The Command Line Tools alone don't have `simctl`. It was tried with Xcode 27.2.

## Example

```swift
import Foundation
import SimulatorWrapper

let simulators = Simulator.client()
do {
    guard let phone = try await simulators.devices().last(where: { $0.isAvailable && $0.name == "iPhone 17" }) else { return }
    try await simulators.boot(phone.id)
    try await simulators.waitForHomeScreen(on: phone.id)
    try await simulators.screenshot(of: phone.id, to: URL(filePath: "/tmp/home.png"))

    let recording = try await simulators.startRecording(of: phone.id, to: URL(filePath: "/tmp/demo.mov"))
    // …use the app…
    try await recording.stop()

    for app in try await simulators.apps(on: phone.id) where !app.isSystemApp {
        print(app.name, app.dataContainer?.path ?? "has no data")
    }
    try await simulators.shutdown(phone.id)
} catch {
    // `error` is a Simulator.Error.
    print(error == .xcodeMissing ? "Install Xcode first" : error.message)
}
```

## What it does

- **Xcode:** `isInstalled` says whether Xcode is there. It is looked for in `DEVELOPER_DIR`, then where `xcode-select` points, then at `/Applications/Xcode.app`. So it is found, too, when `xcode-select` points at the Command Line Tools.
- **Devices:** `devices` gives every simulator, sorted by OS and then by name. A device whose OS was removed from Xcode is there too, with `isAvailable` false. `lastStarted` says when a device last started: an app that reads the list every few seconds can notice a restart by it, because the state is `booted` before and after. The other calls name a device by its `id`, the UDID.
- **Starting and stopping:** `boot` and `reboot` return when the device has finished starting. It has no window until Xcode's Device Hub is opened (Simulator.app in older versions). `boot` for a device that is booted, and `shutdown` for one that is shut down, do nothing. `shutdownAll` shuts down every device.
- **The home screen:** after `boot` and `reboot`, the screen shows the Apple logo for some seconds more. `waitForHomeScreen` waits until the home screen is there. Its wallpaper, icons and widgets may still be loading then. For a device that has been on for longer it returns at once, or after the `timeout` below if an app keeps the edges of the screen black, as they are during a start.
- **Screenshots:** `screenshot` saves a PNG, or a JPEG, TIFF, BMP or GIF. It replaces a file that is there.
- **Recordings:** `startRecording` returns when it records, and gives a `Recording`. Its `stop()` returns when the movie is complete, in HEVC or H.264. Keep the recording until then: when nothing holds it any more, or the app quits, it ends. A device takes one recording at a time.
- **Apps:** `apps` gives the installed apps with their names, and the system's own. `container` finds one folder of an app: its bundle, its data, or an app group.
- **Files:** `dataFolder`, `dataContainer`, `groupContainers` and `container` are plain folders on your Mac. Read them with `FileManager`.
- **Errors:** every call throws a `Simulator.Error`, as a typed throw. Its `message` has words an app can show. The home screen, screenshots, recordings and apps need a device that is booted, and throw `notBooted` for another one.

### iPhone Duo

An iPhone Duo has two screens. The outer one is on while the phone is closed, and that is how it starts. The inner one is on while it is open. `screenshot` and `startRecording` take the one you name, and the outer one if you name none:

```swift
try await simulators.screenshot(of: duo.id, screen: .inner, to: URL(filePath: "/tmp/inner.png"))
```

The screen that is off gives a black picture or movie. Only Device Hub can open and close the phone: `simctl` can't. A simulator with one screen throws `failed` for `.inner`.

### Settings

`Simulator.client(settings:)` takes the time limits, in seconds. Start from `.defaults` and change only what you need:

```swift
var settings = Simulator.Settings.defaults
settings.longTimeout = 10 * 60   // for a slow Mac
let simulators = Simulator.client(settings: settings)
```

- `timeout` (30 seconds): each quick command, such as listing the devices or taking a screenshot.
- `longTimeout` (5 minutes): `boot`, `shutdown`, `shutdownAll`, `reboot` and `waitForHomeScreen`, and how long the end of a recording may take.

A time under 1 second, or NaN, becomes 1 second, and `.infinity` means no limit. A call that runs out of time throws `timedOut`.

## Testing your own code

Pass your code an `any Simulator.Client`, and in its tests pass a fake. The models have public initializers, so a fake can make them:

```swift
struct FakeSimulators: Simulator.Client {
    var all: [Simulator.Device]

    func devices() async throws(Simulator.Error) -> [Simulator.Device] { all }

    // …and the protocol's other methods.
}
```

A method that the package gets later doesn't break your fake: until you add it, it throws `notSupported`. `waitForHomeScreen` is the first one.

## Use it in a project

This is the `SimulatorWrapper` product of the `mobile-emulators` package. The [main README](../README.md#use-it-in-a-project) says how to add it to your `Package.swift`.

An app with the App Sandbox can't use `simctl`.

## Tests

```sh
swift test
```

If the tests don't compile because `TestingMacros` isn't found, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of `swift test`: the Command Line Tools alone can't build them. The tests need no simulator: a small program stands in for `simctl`.

The live tests run the real `simctl`, and only when `SIMULATOR_WRAPPER_LIVE` is set:

```sh
SIMULATOR_WRAPPER_LIVE=1 swift test --filter LiveTests
```

They make four iPhones, one of them an iPhone Duo, boot them, install a small app, and delete them again, in about two minutes. The iPhones are in device sets of their own, apart from your simulators.
