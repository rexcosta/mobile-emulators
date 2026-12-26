# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

Use Xcode's toolchain for every build and test. `xcode-select` points at the Command Line Tools, where SwiftPM can't find Swift Testing's macros, so the tests don't compile there. That failure is not a code bug.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build --build-tests                       # everything, tests included
swift test                                      # all tests
swift test --filter BootTests                   # one suite
swift test --filter 'ScreenshotTests/aGIFIsMadeFromAPNG'  # one test
SIMULATOR_WRAPPER_LIVE=1 swift test --filter LiveTests    # with the real simctl, about two minutes
```

`LiveTests` make iPhones in device sets of their own (`simctl --set <folder>`) and delete them, so the user's simulators stay as they are. Try things out the same way: a plain `simctl shutdown all` or `delete` would hit the user's own.

## Architecture

A Swift package for macOS 14+, in Swift 6 language mode, with one target, `SimulatorWrapper`. Every public type is `Sendable`, and every public method throws a `Simulator.Error`, as a typed throw.

- **The public API**, in the `Simulator` namespace: `Simulator.swift` (the `Client` and `Recording` protocols, and the calls with fewer parameters), `SimulatorModels.swift`, `SimulatorError.swift` and `Settings.swift`.
- **`CommandLine/`**, all internal: `SimctlCommandLine` is what `Simulator.client(settings:)` gives, and `SimctlRecording` is a recording. `HomeScreen.swift` waits for the home screen. `SimctlAnswers.swift` reads what simctl prints: failures, devices, apps.
- **`CommandRunner.swift`**: the `CommandRunner` protocol and `ProcessRunner` (swift-subprocess). Every command goes through a `CommandRunner`, which gives time limits, cancelling and the test stubs. It's a copy of gh-wrapper's, with a choice of stop signal: this package doesn't depend on that one.

A call runs simctl with `run`, which throws simctl's words when it fails, or with `simctl` and `.successful()` when it has to read the exit code first. It passes `settings.longTimeout` for a command that starts or stops a device.

A recording is a task that runs `recordVideo`. Cancelling that task sends one SIGINT. A second task, which nobody cancels, waits for the first one, checks the movie, and is what `stop()` waits for.

### What simctl does that isn't obvious

All of it was seen with Xcode 27.2.

- The exit code is the error's code cut to a byte: 512 ("couldn't be saved") exits with 0. `successful()` also looks for "An error was encountered processing the command". The words are on the next line.
- Error 405 is "in current state: …": the device isn't in the right state. For `shutdown` it means that it's off already, for `bootstatus -b` that something else booted it in the same moment, and otherwise `notBooted`.
- `boot` and `reboot` return before the device is ready, and `boot` says "Booted" for a device that is shutting down. `bootstatus -b` boots and waits. It also ends well when the device is shut down meanwhile, so `boot` looks at the state after it.
- After `bootstatus` says "Finished", the screen still shows the Apple logo: for 4 to 7 seconds on a fast Mac. `simctl` doesn't say when the home screen is there, but iOS says when it has started. `spawn <udid> notifyutil -g com.apple.springboard.finishedstartup` prints 0 until then, and SpringBoard's process number after that.
- The logo goes 1 to 2 seconds after that. It fades out, the icons fade in, and the wallpaper comes last: on a first start of iOS 26.2, 10 seconds later. So `waitForHomeScreen` also looks at pictures. During a start, all is black but the middle, and every home screen had something in the outer tenth.
- Only SpringBoard, the home screen of iPhones and iPads, sets that number. For an OS that doesn't, the picture alone decides, after `timeout`.
- `screenshot` takes half a second, and 5 or more while a device starts. For `-`, which should be standard output, it makes a file with that name.
- With a device that is shut down, `screenshot` hangs for a minute, and `recordVideo` says that it records, and makes an empty file. The state is checked first.
- `recordVideo` completes its movie on one SIGINT. It misses a SIGINT while it starts, before "Recording started". A second one cancels that, and simctl warns that the movie may then be corrupt. SIGTERM leaves an empty file, and the device then refuses recordings until its next start.
- `recordVideo` goes on when the device is shut down, and when the app is gone: a loop next to it ends it then. By then nobody reads its messages, so it has to ignore SIGPIPE, or it dies before the movie is complete.
- The help lists `gif` for screenshots, but simctl refuses it.
- `listapps` prints a property list of the old kind. `PropertyListDecoder` can't read an emoji in it, and `PropertyListSerialization` can.
- `get_app_container … data` prints "(null)" and exits with 0 for an app without data. With a group's own identifier it answers an unknown group with its help, so the client asks for `groups` and looks for the line.
- `lastUsedAt` in `list -j` isn't only the time of the last start. CoreSimulator's `markUsed` sets it to now as well, also for a device that is off or never started. From its code, Xcode calls that when a device is chosen as the run destination.
- So `lastStarted` is `SIMULATOR_BOOT_TIME` in `var/run/launchd_bootstrap.plist` on the device's disk. Each start writes that file, for the device's `launchd_sim`. `markUsed`, a shutdown and a rename leave it alone, and an erase deletes it. A clone gets a copy, so `SIMULATOR_UDID` in it has to be the device's own. The process `launchd_sim` started at the same time, but it is there only while the device runs.
- `list -j` still has devices whose OS or model was removed. Two runtimes can have the same name, because some are for one model only.
- An iPhone Duo has two screens of its own, and `io` can't choose: `--display=1` is the outer one, `--display=3` the inner one. The client knows the Duo by its model, and gives no other model the option: `simctl` finds a single screen by itself. An Apple TV has no built-in screen to name, and on an iPhone with one screen, 3 is CarPlay's, which hangs.
- The Duo starts closed, with the inner screen off, and `simctl` can't open it. The inner screen was only seen while it was off: black. Both screens share the one recording that a device takes at a time.
- ImageIO makes a valid GIF of a very big screen in one color, but can't read it back. The Duo's inner screen gives one while it is off.

To grow the API:

- A method added to a protocol gets a default in a protocol extension that throws `.notSupported("<method>")`, as `waitForHomeScreen` has, so apps' fakes keep compiling.
- A call with fewer parameters goes in the extension of `Simulator.Client`. One with the requirement's full signature would become its default implementation, and call itself.
- A new error case needs its `message` and an arm in the hand-written `==`, which ignores `underlying`.
- A new time limit is a field of `Simulator.Settings`. Its `didSet` and the `init` apply `asTimeLimit`, so it is at least 1 second.

## Rules

- No singletons: callers make a client with `Simulator.client()` and pass it in.
- Never build a line for this Mac's shell from text. The one `/bin/sh` line (watching a recording) never changes, and takes the rest as arguments.
- Keep `README.md` in step with changes to public behavior. Its examples are also in `PublicAPITests`, so that they compile.
- Doc comments and the README use short, plain sentences that say what a thing does and why. Write new ones the same way.

## Tests

Swift Testing (`@Suite`, `@Test`, `#expect`), not XCTest.

- **`StubRunner`** stands in for simctl: tests check the exact commands, and answer with what the real one prints, from `Fixtures`.
- **`StandInSimctl`** is simctl as a small shell program, run by the real `ProcessRunner`: for signals, cancelling, file names, and what is left behind.
- **`EveryCallTests`** run each call without Xcode, cancelled, and with a device that is gone or shut down. Add a new call to its list.
- A wait in a test goes through `eventually`, which gives up after 10 seconds.
