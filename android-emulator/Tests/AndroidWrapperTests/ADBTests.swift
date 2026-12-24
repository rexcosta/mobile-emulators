import Foundation
import Testing
@testable import AndroidWrapper

@Suite struct ADBTests {
    @Test(arguments: [
        ("/sdcard/Download", "/sdcard/Download"), ("a b", "'a b'"), ("", "''"), ("it's", #"'it'\''s'"#), ("$(rm -rf /)", "'$(rm -rf /)'"),
        ("a;b", "'a;b'"), ("two\nlines", "'two\nlines'"), ("~", "'~'"), ("é✓", "'é✓'"), ("com.example/.Main$Inner", "'com.example/.Main$Inner'"),
    ])
    func eachArgumentIsQuotedForTheDevicesShell(argument: String, quoted: String) {
        #expect(ADB.quoted(argument) == quoted)
    }

    @Test func theWordsLeaveOutAdbsNotesAndPrefixes() {
        #expect(ADB.words(of: .err("* daemon not running; starting now at tcp:5037\n* daemon started successfully\nerror: closed\n")) == "closed")
        #expect(ADB.words(of: .err("adb: error: failed to copy 'a' to '/b': remote no space left\n")) == "failed to copy 'a' to '/b': remote no space left")
        #expect(ADB.words(of: .err("adb: warning: skipping special file '/x'\nadb: error: it broke\n")) == "it broke")
        #expect(ADB.words(of: .out("Failure [X]\r\n", exit: 1)) == "Failure [X]")
        #expect(ADB.words(of: .err("", exit: 7)) == "The command failed with code 7")
    }

    @Test(arguments: [
        ("error: device offline\n", .notReady(.offline)), ("adb: device offline\n", .notReady(.offline)),
        ("adb: error: failed to get feature set: device offline\n", .notReady(.offline)),
        ("error: device unauthorized.\nThis adb server's $ADB_VENDOR_KEYS is not set\nTry 'adb kill-server' if that seems wrong.\n", .notReady(.unauthorized)),
        ("error: device still authorizing\n", .notReady(.other("authorizing"))), ("error: device still connecting\n", .notReady(.other("connecting"))),
        ("error: device 'emulator-5554' not found\n", .notFound), ("adb: error: failed to get feature set: device 'x' not found\n", .notFound),
        ("* daemon not running; starting now at tcp:5037\n* daemon started successfully\nerror: device 'x' not found\n", .notFound),
    ] as [(String, Android.Error)])
    func aDeviceThatAdbCannotUseIsNamedByItsState(stderr: String, error: Android.Error) async {
        await #expect(throws: error) { try await StubRunner(.err(stderr)).client().adb.run(["shell", "id"], on: .emulator) }
    }

    @Test func aCommandOfTheDeviceMaySayWhatAdbSays() async throws {
        // Not adb's own line: it has no "error:" or "adb:" in front.
        let result = try await StubRunner(.err("tool: device offline\n")).client().adb.run(["shell", "tool"], on: .emulator)
        #expect(result.exitCode == 1)
    }

    @Test func adbGetsTheSerialAndTheTimeLimit() async throws {
        let runner = StubRunner(.ok)
        let client = runner.client(settings: Android.Settings(timeout: 7))
        _ = try await client.adb.run(["reboot"], on: .phone)
        _ = try await client.adb.run(["devices"], timeout: 9)
        #expect(runner.calls == [
            .init(executable: "/sdk/platform-tools/adb", arguments: ["-s", "R5CT10ABCDE", "reboot"], timeout: 7),
            .init(executable: "/sdk/platform-tools/adb", arguments: ["devices"], timeout: 9),
        ])
    }
}

/// What every area has in common. Each closure is one call of one area.
@Suite struct EveryAreaTests {
    // Plain `throws`: before macOS 15, an array can't hold functions with typed throws.
    typealias Call = @Sendable (CommandLineClient) async throws -> Void
    static let calls: [(String, Call)] = [
        ("devices.list", { c in _ = try await c.devices.list() }),
        ("devices.info", { c in _ = try await c.devices.info(of: .emulator) }),
        ("devices.waitUntilBooted", { c in try await c.devices.waitUntilBooted(.emulator) }),
        ("devices.reboot", { c in try await c.devices.reboot(.emulator) }),
        ("devices.enableRoot", { c in try await c.devices.enableRoot(on: .emulator) }),
        ("emulators.list", { c in _ = try await c.emulators.list() }),
        ("emulators.start", { c in _ = try await c.emulators.start("Pixel_9_API_36") }),
        ("emulators.shutDown", { c in try await c.emulators.shutDown(.emulator) }),
        ("emulators.snapshots", { c in _ = try await c.emulators.snapshots(of: .emulator) }),
        ("emulators.saveSnapshot", { c in try await c.emulators.saveSnapshot("a", of: .emulator) }),
        ("emulators.loadSnapshot", { c in try await c.emulators.loadSnapshot("a", on: .emulator) }),
        ("emulators.deleteSnapshot", { c in try await c.emulators.deleteSnapshot("a", of: .emulator) }),
        ("screen.screenshot", { c in _ = try await c.screen.screenshot(of: .emulator) }),
        ("screen.startRecording", { c in _ = try await c.screen.startRecording(of: .emulator, to: URL(filePath: "/tmp/AndroidWrapperTests.mp4")) }),
        ("files.list", { c in _ = try await c.files.list("/sdcard", on: .emulator) }),
        ("files.read", { c in _ = try await c.files.read("/sdcard/a", on: .emulator) }),
        ("files.pull", { c in try await c.files.pull("/sdcard/a", from: .emulator, to: URL(filePath: "/tmp/AndroidWrapperTests-a")) }),
        ("files.push", { c in try await c.files.push(URL(filePath: "/bin/ls"), to: "/sdcard/a", on: .emulator) }),
        ("files.makeFolder", { c in try await c.files.makeFolder("/sdcard/a", on: .emulator) }),
        ("files.delete", { c in try await c.files.delete("/sdcard/a", on: .emulator) }),
        ("apps.list", { c in _ = try await c.apps.list(on: .emulator) }),
        ("apps.install", { c in try await c.apps.install(URL(filePath: "/bin/ls"), on: .emulator) }),
        ("apps.uninstall", { c in try await c.apps.uninstall("com.example.app", from: .emulator) }),
        ("apps.launch", { c in try await c.apps.launch("com.example.app", on: .emulator) }),
        ("apps.forceStop", { c in try await c.apps.forceStop("com.example.app", on: .emulator) }),
        ("apps.clearData", { c in try await c.apps.clearData(of: "com.example.app", on: .emulator) }),
        ("apps.open", { c in try await c.apps.open(URL(string: "myapp://settings")!, on: .emulator) }),
    ]

    @Test(arguments: calls.indices) func aCancelledTaskThrowsCancelled(index: Int) async {
        let client = StubRunner { _ in throw CancellationError() }.client()
        await #expect(throws: Android.Error.cancelled, "\(Self.calls[index].0)") { try await Self.calls[index].1(client) }
    }

    @Test(arguments: calls.indices) func withoutAdbNothingRuns(index: Int) async {
        let runner = StubRunner(.ok)
        let client = runner.client(tools: Android.Tools(adb: nil, emulator: URL(filePath: "/sdk/emulator/emulator")))
        await #expect(throws: Android.Error.adbMissing, "\(Self.calls[index].0)") { try await Self.calls[index].1(client) }
        #expect(runner.calls.isEmpty)
    }

    @Test(arguments: calls.indices) func aDeviceThatWentAwayIsNotFound(index: Int) async {
        let (name, call) = Self.calls[index]
        guard !["devices.list", "emulators.list", "emulators.start"].contains(name) else { return }  // They ask about no single device.
        let client = StubRunner(.err("error: device 'emulator-5554' not found\n")).client()
        await #expect(throws: Android.Error.notFound, "\(name)") { try await call(client) }
    }

    @Test(arguments: ["shutDown", "snapshots", "saveSnapshot", "loadSnapshot", "deleteSnapshot"]) func aPhoneIsNotAnEmulator(call: String) async {
        let runner = StubRunner(.ok)
        let emulators = runner.client().emulators
        await #expect(throws: Android.Error.notAnEmulator) {
            switch call {
            case "shutDown": try await emulators.shutDown(.phone)
            case "snapshots": _ = try await emulators.snapshots(of: .phone)
            case "saveSnapshot": try await emulators.saveSnapshot("a", of: .phone)
            case "loadSnapshot": try await emulators.loadSnapshot("a", on: .phone)
            default: try await emulators.deleteSnapshot("a", of: .phone)
            }
        }
        #expect(runner.calls.isEmpty)
    }
}
