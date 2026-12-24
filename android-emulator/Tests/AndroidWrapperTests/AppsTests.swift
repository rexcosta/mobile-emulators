import Foundation
import Testing
@testable import AndroidWrapper

@Suite struct AppsTests {
    private let app = "com.example.app"

    /// A device whose shell answers by the start of the line; `pm path` finds the app unless `isInstalled` is false.
    private func runner(isInstalled: Bool = true, _ answer: CommandResult = .ok) -> StubRunner {
        StubRunner { ($0.shell ?? "").hasPrefix("pm path") ? (isInstalled ? .out("package:/data/app/base.apk\n") : .out("", exit: 1)) : answer }
    }

    @Test func thePackageNamesAreSorted() async throws {
        let runner = StubRunner(.out("package:com.example.b\npackage:com.example.a\r\n\npackage:org.example\n"))
        let apps = runner.client().apps
        #expect(try await apps.list(on: .emulator) == ["com.example.a", "com.example.b", "org.example"])
        _ = try await apps.list(on: .emulator, includingSystem: true)
        #expect(runner.shellLines == ["pm list packages -3", "pm list packages"])
    }

    @Test func installingUpdatesAnAppThatIsThere() async throws {
        let runner = StubRunner(.out("Performing Streamed Install\nSuccess\n"))
        try await runner.client().apps.install(URL(filePath: "/tmp/my app.apk"), on: .emulator)
        #expect(runner.commands == [["install", "-r", "/tmp/my app.apk"]])
        #expect(runner.calls.first?.timeout == 6)
    }

    @Test(arguments: [
        ("adb: failed to install a.apk: Failure [INSTALL_FAILED_VERSION_DOWNGRADE: Downgrade detected: Update version code 1 is older than current 2]\n", .refused("INSTALL_FAILED_VERSION_DOWNGRADE")),
        ("adb: failed to install a.apk: Failure [INSTALL_FAILED_INSUFFICIENT_STORAGE]\n", .refused("INSTALL_FAILED_INSUFFICIENT_STORAGE")),
        ("adb: failed to stat /tmp/a.apk: No such file or directory\n", .notFound),
        ("adb: filename doesn't end .apk or .apex: /tmp/a.txt\n", .failed("filename doesn't end .apk or .apex: /tmp/a.txt")),
    ] as [(String, Android.Error)])
    func anInstallThatFailsSaysWhy(stderr: String, error: Android.Error) async {
        await #expect(throws: error) { try await StubRunner(.err(stderr)).client().apps.install(URL(filePath: "/tmp/a.apk"), on: .emulator) }
    }

    @Test func anOlderAdbExitsWithZeroThoughAndroidRefuses() async {
        await #expect(throws: Android.Error.refused("INSTALL_FAILED_OLDER_SDK")) {
            try await StubRunner(.out("Performing Push Install\nFailure [INSTALL_FAILED_OLDER_SDK]\n")).client().apps.install(URL(filePath: "/tmp/a.apk"), on: .emulator)
        }
        await #expect(throws: Android.Error.refused("DELETE_FAILED_INTERNAL_ERROR")) {
            try await runner(.out("Failure [DELETE_FAILED_INTERNAL_ERROR]\n")).client().apps.uninstall(app, from: .emulator)
        }
    }

    @Test func uninstallingTellsAMissingAppFromARefusal() async throws {
        let done = runner(.out("Success\n"))
        try await done.client().apps.uninstall(app, from: .emulator)
        #expect(done.commands == [["uninstall", app]])
        let refusal = CommandResult.out("Failure [DELETE_FAILED_DEVICE_POLICY_MANAGER]\n", exit: 1)
        await #expect(throws: Android.Error.refused("DELETE_FAILED_DEVICE_POLICY_MANAGER")) { try await runner(refusal).client().apps.uninstall(app, from: .emulator) }
        // Older Androids say the same of a missing app as of any other trouble.
        await #expect(throws: Android.Error.notFound) {
            try await runner(isInstalled: false, .out("Failure [DELETE_FAILED_INTERNAL_ERROR]\n", exit: 1)).client().apps.uninstall(app, from: .emulator)
        }
    }

    @Test func launchingStartsTheFirstIconAsTheHomeScreenDoes() async throws {
        let runner = StubRunner { ($0.shell ?? "").hasPrefix("cmd package") ? .out("com.example.app/.Main$Home\ncom.example.app/.Settings\n") : .out("Starting: Intent { … }\n") }
        try await runner.client().apps.launch(app, on: .emulator)
        #expect(runner.shellLines == [
            "cmd package query-activities --components com.example.app",
            "am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -f 0x10200000 -n 'com.example.app/.Main$Home'",
        ])
    }

    @Test func anAppWithoutAnIconOrThatIsMissingIsNotFound() async {
        await #expect(throws: Android.Error.notFound) { try await StubRunner(.out("No activities found\n")).client().apps.launch(app, on: .emulator) }
    }

    @Test func amExitsWithZeroThoughNothingOpened() async {
        let words = "Error: Activity not started, unable to resolve Intent { act=android.intent.action.VIEW dat=myapp://settings flg=0x10000000 }"
        await #expect(throws: Android.Error.notFound) {
            try await StubRunner(.err("Starting: Intent { … }\n\(words)\n", exit: 0)).client().apps.open(URL(string: "myapp://settings")!, on: .emulator)
        }
        await #expect(throws: Android.Error.failed("Permission Denial: starting Intent { … }")) {
            try await StubRunner(.err("Error: Permission Denial: starting Intent { … }\n", exit: 0)).client().apps.open(URL(string: "myapp://settings")!, on: .emulator)
        }
    }

    @Test func aWarningIsNotAFailure() async throws {
        let runner = StubRunner(.err("Warning: Activity not started, its current task has been brought to the front\n", exit: 0))
        try await runner.client().apps.open(URL(string: "https://example.com/a?b=1&c='$(id)'")!, on: .emulator)
        #expect(runner.shellLines == ["am start -a android.intent.action.VIEW -d 'https://example.com/a?b=1&c='\\''$(id)'\\'''"])
    }

    @Test func stoppingAndClearingNameTheApp() async throws {
        let runner = runner(.out("Success\n"))
        try await runner.client().apps.forceStop(app, on: .emulator)
        try await runner.client().apps.clearData(of: app, on: .emulator)
        #expect(runner.shellLines == ["pm path com.example.app", "am force-stop com.example.app", "pm clear com.example.app"])
    }

    @Test func stoppingOrClearingAMissingAppIsNotFound() async {
        // `am force-stop` says nothing about it.
        await #expect(throws: Android.Error.notFound) { try await runner(isInstalled: false).client().apps.forceStop(app, on: .emulator) }
        await #expect(throws: Android.Error.notFound) { try await runner(isInstalled: false, .err("Failed\n")).client().apps.clearData(of: app, on: .emulator) }
        await #expect(throws: Android.Error.failed("Failed")) { try await runner(.err("Failed\n")).client().apps.clearData(of: app, on: .emulator) }
    }

    @Test func anAppIsNotTakenForMissingWhileAndroidStarts() async {
        let runner = StubRunner(.err("cmd: Can't find service: package\n", exit: 20))
        await #expect(throws: Android.Error.failed("cmd: Can't find service: package")) { try await runner.client().apps.forceStop(app, on: .emulator) }
    }

    @Test(arguments: ["", "-r", "com.example app", "com.example;reboot", "com/example", "../x"]) func aNameThatIsNoPackageIsNotFound(name: String) async {
        let runner = StubRunner(.ok)
        let apps = runner.client().apps
        await #expect(throws: Android.Error.notFound) { try await apps.uninstall(name, from: .emulator) }
        await #expect(throws: Android.Error.notFound) { try await apps.launch(name, on: .emulator) }
        await #expect(throws: Android.Error.notFound) { try await apps.forceStop(name, on: .emulator) }
        await #expect(throws: Android.Error.notFound) { try await apps.clearData(of: name, on: .emulator) }
        #expect(runner.calls.isEmpty)
    }
}
