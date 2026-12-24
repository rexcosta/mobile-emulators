import Foundation
import Testing
@testable import AndroidWrapper

private let name = "Pixel_9_API_36"
private let online = "List of devices attached\nemulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1\n"
private let offline = "List of devices attached\nemulator-5554          offline transport_id:1\n"
private let nothing = "List of devices attached\n\n"

@Suite struct EmulatorListTests {
    private func runner(avds: CommandResult, devices: String = nothing) -> StubRunner {
        StubRunner { call in
            switch call.command {
            case ["-list-avds"]: avds
            case ["devices", "-l"]: .out(devices)
            default: .out("\(name)\r\nOK\r\n")
            }
        }
    }

    @Test func eachAVDComesWithItsFilesAndTheEmulatorThatRunsIt() async throws {
        let runner = runner(avds: .out("Medium_Phone\n\(name)\n"), devices: online)
        let info = AVDInfo(displayName: "Pixel 9 API 36", apiLevel: 36, hasGooglePlay: true)
        #expect(try await runner.client(avdInfo: { $0 == name ? info : AVDInfo() }).emulators.list() == [
            Android.VirtualDevice(name: "Medium_Phone", displayName: nil, apiLevel: nil, hasGooglePlay: nil, emulator: nil),
            Android.VirtualDevice(name: name, displayName: "Pixel 9 API 36", apiLevel: 36, hasGooglePlay: true, emulator: .emulator),
        ])
        #expect(runner.calls.first == .init(executable: "/sdk/emulator/emulator", arguments: ["-list-avds"], timeout: 4))
    }

    @Test func linesOfTheEmulatorsLogAreNotAVDs() async throws {
        let avds = "INFO    | Storing crashdata in: /tmp/android-me/emu-crash.db, detection is enabled for process: 71\n\(name)\nWARNING | cannot write\n"
        #expect(try await runner(avds: .out(avds)).client().emulators.list().map(\.name) == [name])
    }

    @Test func aMacWithoutAVDsHasAnEmptyList() async throws {
        #expect(try await runner(avds: .out("")).client().emulators.list() == [])
    }

    @Test func aFailureGivesTheEmulatorsWords() async {
        await #expect(throws: Android.Error.failed("it broke")) {
            try await runner(avds: .out("INFO         | Android emulator version 36\nERROR        | it broke\n", exit: 1)).client().emulators.list()
        }
    }

    @Test func withoutTheEmulatorNothingRuns() async {
        let runner = StubRunner(.ok)
        let emulators = runner.client(tools: Android.Tools(adb: URL(filePath: "/sdk/platform-tools/adb"), emulator: nil)).emulators
        await #expect(throws: Android.Error.emulatorMissing) { try await emulators.list() }
        await #expect(throws: Android.Error.emulatorMissing) { try await emulators.start(name) }
        #expect(runner.calls.isEmpty)
    }
}

@Suite struct StartTests {
    /// A Mac where `devices` is what adb lists, one after the other, and the last one from then on.
    private func runner(devices: [String], booted: [CommandResult] = [.out("1\n")], log: String = "") -> StubRunner {
        let devices = Turns(devices), booted = Turns(booted)
        return StubRunner { call in
            switch call.command.first {
            case "-list-avds": return .out("Medium_Phone\n\(name)\n")
            case "devices": return .out(devices.next())
            case "emu": return .out("\(name)\r\nOK\r\n")
            case "shell": return booted.next()
            case "-avd":
                try Data(log.utf8).write(to: Self.log(of: call))
                return .out("4242\n")
            default: return .err("unexpected: \(call)")
            }
        }
    }

    private static func launches(_ runner: StubRunner) -> [StubRunner.Call] { runner.calls.filter { $0.command.first == "-avd" } }
    private static func log(of launch: StubRunner.Call) -> URL { URL(filePath: launch.arguments[2]) }

    @Test func itStartsTheAVDAndWaitsUntilAndroidHasStarted() async throws {
        // adb can lose the device right after it has listed it.
        let gone = CommandResult.err("error: device 'emulator-5554' not found\n")
        let runner = runner(devices: [nothing, nothing, offline, online], booted: [.err("error: device offline\n"), gone, .out("1\n")])
        // As adb lists it at the end, not as it was first seen: offline, without a model.
        #expect(try await runner.client().emulators.start(name) == .emulator)
        let launch = try #require(Self.launches(runner).first)
        #expect(Self.launches(runner).count == 1)
        #expect(launch.executable == "/bin/sh")
        #expect(Array(launch.arguments.dropFirst(3)) == ["/sdk/emulator/emulator", "-avd", name])
        #expect(runner.shellLines == ["getprop sys.boot_completed", "getprop sys.boot_completed", "getprop sys.boot_completed"])
        #expect(!FileManager.default.fileExists(atPath: Self.log(of: launch).path), "the log stays behind")
    }

    @Test func eachOptionIsAnArgument() async throws {
        let runner = runner(devices: [nothing, online])
        let options = Android.StartOptions(showsWindow: false, coldBoot: true, wipesData: true, extraArguments: ["-gpu", "host", "-prop", "a=b c"])
        _ = try await runner.client().emulators.start(name, options: options)
        #expect(Self.launches(runner).map(\.command) == [["-avd", name, "-no-window", "-no-snapshot-load", "-wipe-data", "-gpu", "host", "-prop", "a=b c"]])
    }

    @Test func anAVDThatRunsAlreadyIsNotStartedTwice() async throws {
        let runner = runner(devices: [online], booted: [.out("\n"), .out("1\n")])
        #expect(try await runner.client().emulators.start(name) == .emulator)
        #expect(Self.launches(runner).isEmpty)
        #expect(runner.shellLines.count == 2, "it waits until Android has started, all the same")
    }

    @Test func theEmulatorIsGivenAsItIsAtTheEnd() async throws {
        // It answers already, and adb still lists it as offline.
        let runner = runner(devices: [offline, online])
        #expect(try await runner.client().emulators.start(name).state == .online)
    }

    @Test func anUnknownAVDIsNotFound() async {
        let runner = runner(devices: [nothing])
        await #expect(throws: Android.Error.notFound) { try await runner.client().emulators.start("Pixel") }
        #expect(Self.launches(runner).isEmpty)
    }

    @Test(arguments: [
        ("INFO         | Android emulator version 36.3.10.0\nFATAL        | Not enough space to create userdata partition.\n", "Not enough space to create userdata partition."),
        ("INFO         | one\nERROR        | first\nWARNING      | two\nERROR        | second\n", "first\nsecond"),
        ("PANIC: Cannot find AVD system path. Please define ANDROID_SDK_ROOT\n", "Cannot find AVD system path. Please define ANDROID_SDK_ROOT"),
        ("INFO         | one\n/bin/sh: /sdk/emulator/emulator: Bad CPU type in executable\n", "/bin/sh: /sdk/emulator/emulator: Bad CPU type in executable"),
        ("INFO         | one\nUSER_WARNING | two\n", "The emulator stopped before Android had started"),
        ("", "The emulator stopped before Android had started"),
        // Only the last ones, for a log with very many.
        ((1...7).map { "ERROR        | \($0)\n" }.joined(), "3\n4\n5\n6\n7"),
    ])
    func anEmulatorThatStopsSaysWhy(log: String, words: String) async throws {
        let runner = runner(devices: [nothing], log: log)
        await #expect(throws: Android.Error.failed(words)) { try await runner.client(isRunning: { $0 != 4242 }).emulators.start(name) }
        #expect(!FileManager.default.fileExists(atPath: Self.log(of: try #require(Self.launches(runner).first)).path), "the log stays behind")
    }

    @Test func anAVDThatSomeoneElseStartsMeanwhileIsUsed() async throws {
        // Ours stops at once, and adb lists the other one a little later.
        let log = "ERROR        | Running multiple emulators with the same AVD is an experimental feature.Please use -read-only flag to enable this feature.\n"
        let runner = runner(devices: [nothing, nothing, nothing, online], log: log)
        #expect(try await runner.client(isRunning: { _ in false }).emulators.start(name) == .emulator)
    }

    @Test func anEmulatorThatIsStillStoppingIsWaitedFor() async throws {
        // Right after `shutDown`, the old emulator can hold the AVD a little longer: the first two launches are refused.
        let refusal = "ERROR        | Running multiple emulators with the same AVD is an experimental feature.Please use -read-only flag to enable this feature.\n"
        let launches = Turns([1, 2, 3]), last = Received<Int>()
        let runner = StubRunner { call in
            switch call.command.first {
            case "-list-avds": return .out("\(name)\n")
            case "devices": return .out(last.values.last == 3 ? online : nothing)
            case "emu": return .out("\(name)\r\nOK\r\n")
            case "-avd":
                last.add(launches.next())
                try Data(refusal.utf8).write(to: Self.log(of: call))
                return .out("4242\n")
            default: return .out("1\n")
            }
        }
        #expect(try await runner.client(isRunning: { _ in last.values.last == 3 }).emulators.start(name) == .emulator)
        #expect(last.values == [1, 2, 3])
    }

    @Test func itGivesUpAtTheBootTimeLimit() async {
        let start = ContinuousClock.now
        await #expect(throws: Android.Error.timedOut) {
            try await runner(devices: [nothing]).client(settings: Android.Settings(bootTimeout: 1)).emulators.start(name)
        }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func aLaunchThatFailsSaysWhy() async {
        let runner = StubRunner { call in
            switch call.command.first {
            case "-list-avds": .out("\(name)\n")
            case "devices": .out(nothing)
            default: .err("sh: cannot make pipe\n", exit: 2)
            }
        }
        await #expect(throws: Android.Error.failed("sh: cannot make pipe")) { try await runner.client().emulators.start(name) }
    }
}

@Suite struct ShutDownTests {
    @Test func itWaitsUntilAdbNoLongerListsTheEmulator() async throws {
        let phone = "R5CT10ABCDE            device usb:1-1 product:shiba model:Pixel_8 device:shiba transport_id:2\n"
        let devices = Turns([online + phone, offline + phone, "List of devices attached\n" + phone])
        let runner = StubRunner { $0.command == ["emu", "kill"] ? .out("OK: killing emulator, bye bye\r\n") : .out(devices.next()) }
        try await runner.client().emulators.shutDown(.emulator)
        // The devices are only counted: nobody is asked for a name while it stops.
        #expect(runner.commands == [["emu", "kill"], ["devices", "-l"], ["devices", "-l"], ["devices", "-l"]])
    }

    @Test func anEmulatorThatStoppedAlreadyIsNotFound() async {
        await #expect(throws: Android.Error.notFound) {
            try await StubRunner(.err("error: could not connect to TCP port 5554: Connection refused\n")).client().emulators.shutDown(.emulator)
        }
    }
}

@Suite struct SnapshotTests {
    private static let table = """
        List of snapshots present on all disks:\r
        ID        TAG                 VM SIZE                DATE       VM CLOCK\r
        --        default_boot           100M 2026-12-22 09:00:00   00:01:23.456\r
        --        logged-in_2.0             0 2026-12-22 09:30:00   00:02:23.456\r
        --        a.name.longer.than.its.column   1.2G 2026-12-22 09:40:00   00:02:23.456\r
        \r
        List of partial (non-loadable) snapshots on 'cache':\r
        ID        TAG                 VM SIZE                DATE       VM CLOCK\r
        --        broken                    0 2026-12-22 09:00:00   00:01:23.456\r
        OK\r

        """

    private func runner(_ answer: CommandResult = .out("OK\r\n")) -> StubRunner {
        StubRunner { call in
            switch call.command {
            case ["emu", "avd", "snapshot", "list"]: .out(Self.table)
            case ["shell", "getprop sys.boot_completed"]: .out("1\n")
            default: answer
            }
        }
    }

    @Test func theNamesAreRead() async throws {
        #expect(try await runner().client().emulators.snapshots(of: .emulator) == ["default_boot", "logged-in_2.0", "a.name.longer.than.its.column"])
    }

    @Test(arguments: ["There is no snapshot available.\r\nOK\r\n", "List of snapshots present on all disks:\r\nNone\r\nOK\r\n"])
    func anAVDWithoutSnapshotsHasAnEmptyList(answer: String) async throws {
        #expect(try await StubRunner(.out(answer)).client().emulators.snapshots(of: .emulator) == [])
    }

    @Test func eachCommandNamesTheSnapshot() async throws {
        let runner = runner()
        let emulators = runner.client().emulators
        try await emulators.saveSnapshot("new.one-1", of: .emulator)
        try await emulators.deleteSnapshot("logged-in_2.0", of: .emulator)
        try await emulators.loadSnapshot("logged-in_2.0", on: .emulator)
        #expect(runner.commands.filter { $0.last != "list" } == [
            ["emu", "avd", "snapshot", "save", "new.one-1"], ["emu", "avd", "snapshot", "delete", "logged-in_2.0"],
            // adb loses the device for a moment, so loading also waits for it.
            ["emu", "avd", "snapshot", "load", "logged-in_2.0"], ["shell", "getprop sys.boot_completed"],
        ])
        #expect(runner.calls.first?.timeout == 6)
    }

    @Test func adbExitsWithZeroButTheEmulatorSaysNo() async {
        let emulators = runner(.out("KO: Snapshot save for snapshot 'a' failed: disk full\r\n")).client().emulators
        await #expect(throws: Android.Error.failed("Snapshot save for snapshot 'a' failed: disk full")) { try await emulators.saveSnapshot("a", of: .emulator) }
    }

    @Test func aMissingSnapshotIsNotFound() async {
        // The emulator itself says "OK" when it deletes one that isn't there.
        let runner = runner()
        await #expect(throws: Android.Error.notFound) { try await runner.client().emulators.loadSnapshot("gone", on: .emulator) }
        await #expect(throws: Android.Error.notFound) { try await runner.client().emulators.deleteSnapshot("gone", of: .emulator) }
        #expect(runner.commands.allSatisfy { $0.last == "list" })
    }

    @Test(arguments: ["", "two words", "a\nkill", "a;b", "é"]) func aNameTheConsoleWouldSplitIsRefused(name: String) async {
        let runner = runner()
        let words = #"A snapshot's name has only letters, digits, ".", "_" and "-""#
        await #expect(throws: Android.Error.failed(words)) { try await runner.client().emulators.saveSnapshot(name, of: .emulator) }
        await #expect(throws: Android.Error.notFound) { try await runner.client().emulators.loadSnapshot(name, on: .emulator) }
        #expect(runner.commands.allSatisfy { $0.last == "list" })
    }
}

@Suite struct AVDInfoTests {
    /// Shortened from an AVD that Android Studio made.
    private static let studio = [
        "/Users/me/.android/avd/Medium_Phone.ini": "avd.ini.encoding=UTF-8\npath=/Users/me/.android/avd/Medium_Phone.avd\npath.rel=avd/Medium_Phone.avd\ntarget=android-36.1\n",
        "/Users/me/.android/avd/Medium_Phone.avd/config.ini": """
            PlayStore.enabled=true
            avd.ini.displayname=Medium Phone
            image.sysdir.1=system-images/android-36.1/google_apis_playstore/arm64-v8a/
            tag.id=google_apis_playstore
            target=android-36.1

            """,
    ]

    private func info(_ files: [String: String], name: String = "Medium_Phone", environment: [String: String] = [:]) -> AVDInfo {
        AVDInfo(name: name, environment: environment, home: "/Users/me") { files[$0] }
    }
    private func info(config: String) -> AVDInfo { info(["/Users/me/.android/avd/A.ini": "path=/a.avd\n", "/a.avd/config.ini": config], name: "A") }

    @Test func theFilesOfAndroidStudioAreRead() {
        #expect(info(Self.studio) == AVDInfo(displayName: "Medium Phone", apiLevel: 36, hasGooglePlay: true))
    }

    @Test func anAVDWithoutFilesHasNoInfo() {
        #expect(info([:]) == AVDInfo())
        #expect(info(["/Users/me/.android/avd/Medium_Phone.ini": "path=/gone.avd\n"]) == AVDInfo())
    }

    @Test func anAVDThatMovedIsReadWhereItIsNow() {
        // As on a new Mac: the ini still has the path of the old one.
        let files = [
            "/Users/me/.android/avd/A.ini": "path=/Users/old/.android/avd/A.avd\npath.rel=avd/A.avd\n",
            "/Users/me/.android/avd/A.avd/config.ini": "avd.ini.displayname=Found\n",
        ]
        #expect(info(files, name: "A").displayName == "Found")
    }

    @Test(arguments: [
        ("image.sysdir.1=system-images/android-34/google_apis/arm64-v8a/\n", 34), ("image.sysdir.1 = system-images/android-35-ext15/default/x86_64/\n", 35),
        ("target=android-24\n", 24), ("image.sysdir.1=system-images/android-Baklava/google_apis/arm64-v8a/\n", nil), ("", nil),
    ])
    func theAPILevelIsReadFromTheSystemImage(config: String, apiLevel: Int?) {
        #expect(info(config: config).apiLevel == apiLevel)
    }

    @Test(arguments: [
        ("tag.id=google_apis_playstore\nPlayStore.enabled=no\n", true), ("tag.id=google_apis\nPlayStore.enabled=true\n", false), ("tag.id=default\n", false),
        ("tag.id=google_apis_playstore_ps16k\n", true), ("tag.id=page_size_16kb\ntag.ids=page_size_16kb,google_apis_playstore\n", true),
        // An image for a watch can have Google Play without saying so.
        ("tag.id=android-wear\n", nil), ("", nil),
    ])
    func googlePlayIsReadFromTheTagsOfTheSystemImage(config: String, hasGooglePlay: Bool?) {
        #expect(info(config: config).hasGooglePlay == hasGooglePlay)
    }

    @Test(arguments: [
        (["ANDROID_AVD_HOME": "/avds"], "/avds"), (["ANDROID_PREFS_ROOT": "/prefs"], "/prefs/avd"), (["ANDROID_PREFS_ROOT": "/prefs"], "/prefs/.android/avd"),
        (["ANDROID_SDK_HOME": "/sdkhome"], "/sdkhome/.android/avd"), (["ANDROID_AVD_HOME": ""], "/Users/me/.android/avd"),
    ])
    func theAVDsAreLookedForWhereTheEmulatorDoes(environment: [String: String], folder: String) {
        let files = ["\(folder)/A.ini": "path=\(folder)/A.avd\n", "\(folder)/A.avd/config.ini": "avd.ini.displayname=Found\n"]
        #expect(info(files, name: "A", environment: environment).displayName == "Found")
        // The emulator runs the first one it finds.
        let both = files.merging(["/Users/me/.android/avd/A.ini": "", "/Users/me/.android/avd/A.avd/config.ini": "avd.ini.displayname=Other\n"]) { found, _ in found }
        #expect(info(both, name: "A", environment: environment).displayName == "Found")
    }
}
