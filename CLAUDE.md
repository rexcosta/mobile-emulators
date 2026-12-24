# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

The repository has two Swift packages, each in a folder of its own:

- **`android-emulator/`**: `AndroidWrapper`, which runs the Android SDK's `adb` and `emulator`.
- **`ios-simulator/`**: `SimulatorWrapper`, which runs Xcode's `simctl`.

Each folder has its own `CLAUDE.md`, with the package's architecture and rules, and what its tools do that isn't obvious. Read it before you change the package. This file has what goes for both.

## Commands

Use Xcode's toolchain for every build and test. `xcode-select` points at the Command Line Tools, where SwiftPM can't find Swift Testing's `TestingMacros` plugin, so the test targets don't compile there. That failure is not a code bug.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build --build-tests                                                    # both packages, tests included
swift test                                                                   # all tests
swift test --filter AndroidWrapperTests                                      # one package
swift test --filter SimulatorWrapperTests.BootTests                          # one suite
swift test --filter 'AndroidWrapperTests.StartTests/eachOptionIsAnArgument'  # one test
```

These run in the top folder. The commands in a package's `CLAUDE.md` run in its own folder. Some suites, such as `BootTests`, are in both packages, so start a filter with the test target.

Each package has `LiveTests`, which run the real tools, and only when a variable is set: `ANDROID_WRAPPER_LIVE_AVD` or `SIMULATOR_WRAPPER_LIVE`. The Android ones change a real emulator: run them only when the user asks.

## How the repository is put together

- **`Package.swift` at the top** offers both products. It is the only one SwiftPM reads when an app adds the repository by its URL. Its targets point into the two folders. Each folder also has a `Package.swift` of its own, to work on that package alone. A change to a target or a dependency goes in both.
- **No shared code.** Each package stands on its own: neither depends on the other, or on gh-wrapper, whose style they follow. `CommandRunner.swift` is a copy of gh-wrapper's in each, and internal. A fix in one may belong in the other too, but the two differ: the one in `ios-simulator` has a choice of stop signal. Don't make a `CommandRunning` target of it: gh-wrapper has one, and SwiftPM refuses an app that uses two packages with a target of the same name.
- **The same shape.** Each package has a namespace with `client(settings:)`, protocols that apps can fake, `Settings` with the time limits, and one `Error` with a `message`, as a typed throw. Keep the two alike.

## Rules

- The top `README.md` has an overview of both packages, and how an app adds them. The details are in each package's own. Keep both in step with changes to public behavior.
- The docs use short, plain sentences that say what a thing does and why. Write new ones the same way.

## Docs

Designs and plans go in `docs/superpowers/`. That folder and `.superpowers/` are local: `.gitignore` keeps them out of the repository.

## PRs

- Do not use `git push` for the `main` branch. Make each change in a branch, and send the branch as a PR.
- Before you make a PR, use the `pr-description` agent. Tell the agent which checks you did.
- Show the title and the body from the agent to the user before you make the PR.
- Do not merge a PR. The user merges the PRs.
