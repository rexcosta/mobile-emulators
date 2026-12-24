# Contributing to mobile-emulators

## What you need

- macOS 14 or later
- Xcode 26 or later, for Swift 6.2
- Only for the live tests: the Android SDK with an AVD for `android-emulator`, and a simulator in Xcode for `ios-simulator`

## Build and test

The repository has two packages, in `android-emulator` and `ios-simulator`. The `Package.swift` at the top has both.

Open it in Xcode, choose the `mobile-emulators-Package` scheme and press ⌘U to run all the tests.

From Terminal:

```sh
swift build --build-tests
swift test
```

For one package alone, do the same in its folder. There, the scheme has the folder's name.

If the tests don't compile with the Command Line Tools, use Xcode's toolchain: put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the command.

The tests need neither the Android SDK nor a simulator: small programs stand in for `adb`, the emulator and `simctl`. The live tests are the exception. They run only when a variable turns them on: see "Tests" in the README of [android-emulator](android-emulator/README.md#tests) and of [ios-simulator](ios-simulator/README.md#tests).

## Code

`CLAUDE.md` says how the repository is put together. The one in each package's folder describes its architecture and the rules of its code. If a change alters public behavior, update the package's `README.md` in the same pull request.

## Branches and pull requests

- `main` accepts changes only through a pull request. Nobody pushes to it.
- Start each change on a new branch from the latest `main`. Give the branch a short name that says what it changes, such as `simulator-wrapper`. Don't give it the name of a folder: git commands can't tell the two apart.
- Open a pull request. The template asks for a summary, the changes, a test plan and notes.
- A change that needs another change that is not merged yet can start from that change's branch. Set the base of its pull request to that branch. Merge such a stack in order, from the bottom, with **Create a merge commit**. A squash or a rebase merge makes new commits, and the next pull request of the stack does not have them.
- After the merge, delete the branch.

## Commits

- Write the subject as an instruction, such as "Add the ios-simulator package", in 72 characters or fewer.
- The repository is public, so each commit shows its email address. To keep your own address private, use the noreply address that GitHub gives you: turn on **Keep my email addresses private** in the email settings of your GitHub account, and set that address with `git config user.email`. With that setting, merges in the browser use it too.

## Editor settings

`.editorconfig` gives the style of the files: 4 spaces in Swift, 2 in JSON, and a newline at the end of each file. Xcode 16 and later follow it.

## Working notes

Git ignores `docs/superpowers`. Designs and plans that you write while you work can stay there, on your Mac.
