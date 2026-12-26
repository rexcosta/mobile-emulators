# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

Use Xcode's toolchain for every build and test. `xcode-select` points at the Command Line Tools, where SwiftPM can't find Swift Testing's macros, so the tests don't compile there. That failure is not a code bug.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build --build-tests                        # everything, tests included
swift test                                       # all tests
swift test --filter StartTests                   # one suite
swift test --filter 'StartTests/eachOptionIsAnArgument'  # one test
```

`LiveTests` run only when `ANDROID_WRAPPER_LIVE_AVD` names an AVD. They start and reboot a real emulator, and change files, apps and snapshots on it. Keep the variable unset, and run them only when the user asks.

## Architecture

A Swift package for macOS 14+, in Swift 6 language mode, with one target, `AndroidWrapper`. Every public type is `Sendable`, and every public method throws an `Android.Error`, as a typed throw.

- **The public API**, in the `Android` namespace: one file per area (`Devices.swift`, `Emulators.swift`, `Screen.swift`, `Files.swift`, `Apps.swift`), with its models and one small protocol, and `AndroidError.swift`, `Settings.swift`. `Defaults.swift` has the calls with fewer parameters.
- **`CommandLine/`**, all internal: `CommandLineClient` is what `Android.client(settings:)` gives. Each area has a type that runs adb (`ADBDevices`, …), over `ADB`.
- **`CommandRunner.swift`**: the `CommandRunner` protocol and `ProcessRunner` (swift-subprocess). Every command goes through a `CommandRunner`, which gives time limits, cancelling and the test stubs. It's a copy of gh-wrapper's: this package doesn't depend on that one.

A method of an area:

- wraps its body in `withAndroidErrors { }`, which turns `CommandError` and `CancellationError` into an `Android.Error`;
- runs commands with `adb.run`, `adb.shell` (the device's shell) or `adb.console` (an emulator's console). They throw when adb can't use the device, or when another emulator has its port. For any other failure, `.successful()` throws the command's words, or the method reads what it means;
- puts a wait in `withTimeLimit`, with one of the limits of `Android.Settings`.

### What adb and Android do that isn't obvious

- `adb shell` passes one line to the device's shell. Everything that comes from the app goes through `ADB.quoted`, or is checked first (package names, snapshot names).
- Exit codes lie: `adb root`, `adb emu` and `am start` exit with 0 when they fail. Their words are read instead ("restarting adbd as root", "KO:", "Error:"). The emulator says "OK" when it deletes a snapshot that isn't there.
- `adb exec-out` has no exit code, and mixes errors into the output. `adb shell` without a terminal gives the bytes untouched.
- An emulator takes the first free port, and its serial is only that port. `adb emu` goes straight to the port, also when adb doesn't list the emulator: a new one isn't listed for about 10 seconds. So before each command on an emulator, `ADB.checkAVD` asks the one at the port for its AVD, which takes 10 milliseconds.
- An emulator that doesn't answer gets no command. It may only be busy, but it can also be another one that is starting: on a busy Mac, that one can be silent for longer than 5 seconds. adb's state doesn't tell them apart: a Medium Phone was `device` for 8 seconds before Android had started. And a command that waits at the console is run later: `emu kill` closes the emulator then.
- While Android starts or stops, adb lists a device as offline, or not at all for a moment: see `ADB.wait`.
- An emulator that is stopping can hold its AVD a little longer than adb lists it, and a new one then stops at once ("multiple emulators with the same AVD"): `start` tries again.
- After `adb reboot`, the old Android still answers for a while, and says that it has started. Only a new boot ID tells them apart.
- A second SIGINT ends `screenrecord` before its video is complete.
- An emulator is started by a shell that ends at once, so it outlives the call and the app. A recording is the opposite: a loop next to its `adb` ends it when the app is gone.
- No `deinit` runs when an app ends, so the video of its recording stays on the device. The name of a video says from which Mac and which process it is (`DeviceVideo`), and `startRecording` first deletes those whose process is gone. That no recorder runs is no sign: after its time limit, a recording waits for `stop()`.

To grow the API:

- A method added to an existing protocol gets a default in a protocol extension that throws `.notSupported("<method>")`, so apps' fakes keep compiling.
- A call with fewer parameters goes in `Defaults.swift`. One with the requirement's full signature would become its default implementation, and call itself.
- A new error case needs its `message` and an arm in the hand-written `==`, which ignores `underlying`.
- A new time limit is a field of `Android.Settings`. Its `didSet` and the `init` apply `asTimeLimit`, so it is at least 1 second.

## Rules

- No singletons: callers make a client with `Android.client()` and pass it in.
- Never build a line for this Mac's shell from text. The two `/bin/sh` lines (starting an emulator, watching a recording) never change, and take the rest as arguments.
- Keep `README.md` in step with changes to public behavior.
- Doc comments and the README use short, plain sentences that say what a thing does and why. Write new ones the same way.

## Tests

Swift Testing (`@Suite`, `@Test`, `#expect`), not XCTest.

- **`StubRunner`** stands in for adb and the emulator: tests check the exact commands, and answer with what the real tools print. The question which AVD has the port, before each command on an emulator, is answered by the stub and not recorded.
- **`StandInDevice`** is adb, an emulator and a device as small shell programs, run by the real `ProcessRunner`: for quoting, signals, cancelling, and what outlives a call.
- **`EveryAreaTests`** run each call of every area cancelled, without adb, and with a device that is gone. Add a new call to its list.
- A wait in a test goes through `eventually`, which gives up after 10 seconds.
