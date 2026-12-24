import Foundation
import Testing
@testable import AndroidWrapper

@Suite struct ErrorTests {
    private static let all: [Android.Error] = [
        .adbMissing, .emulatorMissing, .notFound, .notReady(.offline), .notReady(.unauthorized), .notReady(.other("recovery")), .notAnEmulator,
        .rootRefused, .permissionDenied, .invalidPath("a"), .invalidPath("b"), .refused("A"), .refused("B"), .timedOut, .notSupported("a"),
        .notSupported("b"), .cancelled, .failed("a"), .failed("b"),
    ]

    @Test func eachErrorEqualsOnlyItself() {
        for (i, a) in Self.all.enumerated() {
            for (j, b) in Self.all.enumerated() { #expect((a == b) == (i == j), "\(a) and \(b)") }
        }
    }

    @Test func theErrorUnderneathIsNotCompared() {
        struct Underneath: Swift.Error {}
        #expect(Android.Error.failed("x", underlying: Underneath()) == .failed("x"))
    }

    @Test func eachErrorHasWordsForPeople() {
        #expect(Self.all.map(\.message) == [
            "adb is not installed", "The Android Emulator is not installed", "Not found", "The device is offline",
            "Allow USB debugging on the phone, then try again", "The device is not ready", "This works only on an emulator",
            "This device doesn't allow root", "Android doesn't allow this without root", "Not a full path on the device: a",
            "Not a full path on the device: b", "Android refused: A", "Android refused: B", "The device took too long to answer",
            "a is not supported", "b is not supported", "Cancelled", "a", "b",
        ])
        #expect(Self.all.filter(\.isSetupProblem) == [.adbMissing, .emulatorMissing])
    }

    @Test func errorsOfTheRunnerAreConverted() {
        #expect(Android.Error(converting: Android.Error.rootRefused) == .rootRefused)
        #expect(Android.Error(converting: CancellationError()) == .cancelled)
        #expect(Android.Error(converting: CommandError.timedOut) == .timedOut)
        let error = CocoaError(.fileNoSuchFile)
        #expect(Android.Error(converting: error) == .failed(error.localizedDescription))
    }
}

@Suite struct SettingsTests {
    @Test func theDefaults() {
        let defaults = Android.Settings.defaults
        #expect([defaults.timeout, defaults.bootTimeout, defaults.longTimeout] == [30, 300, 600])
        #expect(Android.Settings() == defaults)
    }

    @Test func aTimeUnderOneSecondIsOneSecond() {
        var settings = Android.Settings(timeout: 0, bootTimeout: .nan, longTimeout: -5)
        #expect([settings.timeout, settings.bootTimeout, settings.longTimeout] == [1, 1, 1])
        settings.timeout = 0.5
        settings.bootTimeout = -.infinity
        settings.longTimeout = .infinity
        #expect([settings.timeout, settings.bootTimeout, settings.longTimeout] == [1, 1, .infinity])
    }
}

@Suite struct ToolsTests {
    private func locate(_ environment: [String: String] = [:], installed: Set<String>) -> [String?] {
        let tools = Android.Tools.locate(environment: environment, home: "/Users/me", isExecutable: installed.contains)
        return [tools.adb?.path, tools.emulator?.path]
    }
    private let studio: Set = ["/Users/me/Library/Android/sdk/platform-tools/adb", "/Users/me/Library/Android/sdk/emulator/emulator"]
    private let shared: Set = ["/Library/Android/sdk/platform-tools/adb", "/Library/Android/sdk/emulator/emulator"]

    @Test func androidStudiosFolderIsFoundWithoutAnyVariable() {
        #expect(locate(installed: studio) == ["/Users/me/Library/Android/sdk/platform-tools/adb", "/Users/me/Library/Android/sdk/emulator/emulator"])
    }

    @Test func anSDKForEveryUserOfTheMacIsFoundToo() {
        #expect(locate(installed: shared) == ["/Library/Android/sdk/platform-tools/adb", "/Library/Android/sdk/emulator/emulator"])
    }

    @Test func theUsersOwnSDKWinsWhenBothAreComplete() {
        #expect(locate(installed: studio.union(shared)) == ["/Users/me/Library/Android/sdk/platform-tools/adb", "/Users/me/Library/Android/sdk/emulator/emulator"])
    }

    /// The emulator looks for Android in its own SDK, so one from an unfinished install can't start anything.
    @Test func aCompleteSDKWinsOverOneThatLacksATool() {
        let unfinished = "/Users/me/Library/Android/sdk/emulator/emulator"
        #expect(locate(installed: shared.union([unfinished])) == ["/Library/Android/sdk/platform-tools/adb", "/Library/Android/sdk/emulator/emulator"])
    }

    @Test func aFolderThatAVariableNamesWinsEvenWhenItLacksATool() {
        let named = "/home/platform-tools/adb"
        #expect(locate(["ANDROID_HOME": "/home"], installed: shared.union([named])) == [named, "/Library/Android/sdk/emulator/emulator"])
    }

    @Test func androidHomeWinsThenAndroidSDKRoot() {
        let installed = studio.union(["/home/platform-tools/adb", "/home/emulator/emulator", "/root/platform-tools/adb", "/root/emulator/emulator"])
        #expect(locate(["ANDROID_HOME": "/home", "ANDROID_SDK_ROOT": "/root"], installed: installed) == ["/home/platform-tools/adb", "/home/emulator/emulator"])
        #expect(locate(["ANDROID_HOME": "", "ANDROID_SDK_ROOT": "/root"], installed: installed) == ["/root/platform-tools/adb", "/root/emulator/emulator"])
    }

    @Test func aFolderWithoutTheToolIsPassedOver() {
        #expect(locate(["ANDROID_HOME": "/gone"], installed: studio) == ["/Users/me/Library/Android/sdk/platform-tools/adb", "/Users/me/Library/Android/sdk/emulator/emulator"])
    }

    @Test func adbMayComeFromHomebrewAndTheEmulatorFromTheSDK() {
        let emulator = "/Users/me/Library/Android/sdk/emulator/emulator"
        #expect(locate(installed: [emulator, "/opt/homebrew/bin/adb"]) == ["/opt/homebrew/bin/adb", emulator])
        #expect(locate(installed: ["/usr/local/bin/adb"]) == ["/usr/local/bin/adb", nil])
    }

    @Test func aMacWithoutThemHasNone() {
        #expect(locate(installed: []) == [nil, nil])
    }

    @Test func theClientOfAnAppLooksOnThisMac() {
        #expect(Android.client().tools == Android.Tools.locate(
            environment: ProcessInfo.processInfo.environment, home: NSHomeDirectory(), isExecutable: FileManager.default.isExecutableFile
        ))
    }
}
