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
    /// The calls on a device. The others ask about no single one.
    static let callsOnADevice = calls.filter { !["devices.list", "emulators.list", "emulators.start"].contains($0.0) }

    @Test(arguments: calls.indices) func aCancelledTaskThrowsCancelled(index: Int) async {
        // While the emulator is asked for its AVD, or after that.
        for avd in [nil, Android.Device.emulator.avdName] {
            let client = StubRunner(avd: avd) { _ in throw CancellationError() }.client()
            await #expect(throws: Android.Error.cancelled, "\(Self.calls[index].0)") { try await Self.calls[index].1(client) }
        }
    }

    @Test(arguments: calls.indices) func withoutAdbNothingRuns(index: Int) async {
        let runner = StubRunner(.ok)
        let client = runner.client(tools: Android.Tools(adb: nil, emulator: URL(filePath: "/sdk/emulator/emulator")))
        await #expect(throws: Android.Error.adbMissing, "\(Self.calls[index].0)") { try await Self.calls[index].1(client) }
        #expect(runner.calls.isEmpty)
    }

    @Test(arguments: callsOnADevice.indices) func aDeviceThatWentAwayIsNotFound(index: Int) async {
        let (name, call) = Self.callsOnADevice[index]
        let client = StubRunner(.err("error: device 'emulator-5554' not found\n")).client()
        await #expect(throws: Android.Error.notFound, "\(name)") { try await call(client) }
    }

    /// The next emulator takes the first free port, and so the serial of the one before.
    @Test(arguments: callsOnADevice.indices) func anotherEmulatorAtThePortIsNotFoundAndLeftAlone(index: Int) async {
        let (name, call) = Self.callsOnADevice[index]
        let runner = StubRunner(avd: "Medium_Phone", .ok)
        await #expect(throws: Android.Error.notFound, "\(name)") { try await call(runner.client()) }
        #expect(runner.calls.isEmpty, "\(name)")
    }

    /// In its first seconds, an emulator has its port, but may not answer. adb doesn't list it yet, and `adb emu` reaches it all the same.
    @Test(arguments: callsOnADevice.indices) func anotherEmulatorThatHasOnlyJustStartedIsLeftAloneToo(index: Int) async {
        let (name, call) = Self.callsOnADevice[index]
        let runner = StubRunner(avd: nil) { call in
            if call.command == .avdName { throw CommandError.timedOut }
            return call.command.first == "devices" ? .out("List of devices attached\n\n") : .ok
        }
        await #expect(throws: Android.Error.notFound, "\(name)") { try await call(runner.client()) }
        #expect(runner.commands.allSatisfy { $0 == .avdName || $0 == ["devices", "-l"] }, "\(name)")
    }

    @Test func aCommandThatRunsAsLongAsTheAppIsNotForAnotherEmulatorEither() async {
        let runner = StubRunner(avd: "Medium_Phone", .ok)
        await #expect(throws: Android.Error.notFound) { try await runner.client().adb.runForThisApp(["shell", "screenrecord"], on: .emulator) { _ in } }
        #expect(runner.calls.isEmpty)
    }

    /// Until Android has started, it may not answer on a busy Mac, and adb lists it already: as offline, and then as online. It would run
    /// the command as soon as it can.
    @Test(arguments: callsOnADevice.indices, ["offline", "device"]) func anEmulatorThatDoesNotAnswerIsLeftAlone(index: Int, state: String) async {
        let (name, call) = Self.callsOnADevice[index]
        let runner = StubRunner(avd: nil) { call in
            if call.command == .avdName { throw CommandError.timedOut }
            return call.command.first == "devices" ? .out("List of devices attached\nemulator-5554          \(state) transport_id:1\n") : .ok
        }
        // `waitUntilBooted` asks again until its time is up.
        let error: Android.Error = state == "offline" && name != "devices.waitUntilBooted" ? .notReady(.offline) : .timedOut
        let settings = Android.Settings(timeout: 1, bootTimeout: 1, longTimeout: 1)
        await #expect(throws: error, "\(name)") { try await call(runner.client(settings: settings)) }
        #expect(runner.commands.allSatisfy { $0 == .avdName || $0 == ["devices", "-l"] }, "\(name)")
    }

    /// It may be busy, as while it saves a snapshot. A call that gave up sooner would fail where it could just wait.
    @Test func anEmulatorGetsAsLongToSayItsAVDAsForAQuickCommand() async throws {
        let runner = StubRunner(avd: nil) { $0.command == .avdName ? .out("Pixel_9_API_36\r\nOK\r\n") : .out("1\n") }
        let client = runner.client(settings: .defaults)
        try await client.files.makeFolder("/sdcard/a", on: .emulator)
        try await client.files.delete("/sdcard/a", on: .emulator)
        try await client.devices.waitUntilBooted(.emulator)
        #expect(runner.calls.filter { $0.command == .avdName }.map(\.timeout) == [30, 30, 10])
        #expect(runner.calls.filter { $0.command != .avdName }.map(\.timeout) == [30, 600, 10])
    }

    /// Whatever adb lists: it can be behind.
    @Test(arguments: [
        (.err("error: could not connect to TCP port 5554: Connection refused\n"), .notFound), (.out(""), .notFound),
        (.out("KO: unknown command, try 'help'\r\n"), .failed("unknown command, try 'help'")),
    ] as [(CommandResult, Android.Error)])
    func anEmulatorThatDoesNotSayItsAVDIsLeftAlone(answer: CommandResult, error: Android.Error) async {
        let runner = StubRunner(avd: nil) { call in
            if call.command == .avdName { return answer }
            return call.command.first == "devices" ? .out("List of devices attached\nemulator-5554          device transport_id:1\n") : .ok
        }
        await #expect(throws: error) { try await runner.client().files.makeFolder("/sdcard/a", on: .emulator) }
        #expect(runner.commands == [.avdName])
    }

    @Test func onlyAnEmulatorWithANameIsAskedForIt() async throws {
        let unnamed = Android.Device(serial: "emulator-5554", state: .online, isEmulator: true, avdName: nil, model: nil)
        for device in [unnamed, .phone] {
            let runner = StubRunner(avd: nil, .ok)
            try await runner.client().files.makeFolder("/sdcard/a", on: device)
            #expect(runner.commands == [["shell", "mkdir -p /sdcard/a"]])
        }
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
