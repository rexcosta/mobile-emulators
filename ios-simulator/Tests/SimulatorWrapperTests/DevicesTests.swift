import Foundation
import Testing
@testable import SimulatorWrapper

@Suite struct DevicesTests {
    @Test func everyDeviceIsListedByItsOSAndThenByItsName() async throws {
        let runner = StubRunner(.out(Fixtures.list))
        let devices = try await runner.client().devices()
        #expect(runner.calls == [.init(arguments: .list, timeout: 4)])
        // As the Finder sorts: 9 comes before 26, and 9 before 17. Two OSes have the same name, and stay apart.
        #expect(devices.map { "\($0.runtime.name), \($0.name)" } == [
            "iOS 9.3, Old one", "iOS 26.2, iPhone 9", "iOS 26.2, iPhone 17 Pro", "iOS 27.0, Gone model", "iOS 27.2, iPhone 18 Pro",
            "iOS 27.2, iPhone 18 Pro", "iOS 27.2, Duo", "visionOS 2.0, Apple Vision Pro",
        ])
        #expect(devices.map(\.id) == (1...8).map(Fixtures.device), "the same order each time, for devices with the same name too")
        #expect(devices.map(\.state) == [.shutdown, .booting, .booted, .shutdown, .shutdown, .shuttingDown, .other("Creating"), .shutdown])
        #expect(devices.map(\.isAvailable) == [false, true, true, false, true, true, true, false])
    }

    @Test func aDeviceSaysWhatItIsAndWhereItsDiskIs() async throws {
        let devices = try await StubRunner(.out(Fixtures.list)).client().devices()
        #expect(devices[2] == Simulator.Device(
            id: Fixtures.booted, name: "iPhone 17 Pro", state: .booted,
            runtime: Simulator.Runtime(identifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-2", name: "iOS 26.2"),
            deviceType: "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro", isAvailable: true,
            dataFolder: URL(filePath: "/Users/me/Library/Developer/CoreSimulator/Devices/\(Fixtures.booted)/data", directoryHint: .isDirectory)
        ))
        #expect(devices[3].deviceType == nil, "Xcode no longer has this model")
    }

    @Test(arguments: [
        ("com.apple.CoreSimulator.SimRuntime.iOS-18-2", "iOS 18.2"), ("com.apple.CoreSimulator.SimRuntime.watchOS-10-0", "watchOS 10.0"),
        ("com.apple.CoreSimulator.SimRuntime.xrOS-2-0", "visionOS 2.0"), ("com.apple.CoreSimulator.SimRuntime.iOS-17-0-1", "iOS 17.0.1"),
        ("com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4", "iOS 27.2"), ("com.apple.CoreSimulator.SimRuntime.iOS", "iOS"), ("", ""),
    ])
    func anOSThatIsGoneIsNamedByItsIdentifier(identifier: String, name: String) {
        #expect(Simulator.Runtime(identifier: identifier).name == name)
    }

    @Test func aRuntimeThatIsListedTwiceIsNoProblem() async throws {
        let runtime = #"{ "identifier" : "a.iOS-27-2", "name" : "iOS 27.2" }"#
        let devices = try await StubRunner(.out(#"{ "runtimes" : [\#(runtime), \#(runtime)], "devices" : {} }"#)).client().devices()
        #expect(devices.isEmpty)
    }

    @Test func anAnswerThatCannotBeReadIsAnError() async throws {
        let error = await #expect(throws: Simulator.Error.self) { try await StubRunner(.out("no JSON")).client().devices() }
        guard case .failed(_, let underlying) = error else { throw try #require(error) }
        #expect(underlying is DecodingError)
    }
}

/// simctl doesn't say when a device started. The device's own disk does: see `DeviceList`.
@Suite struct LastStartedTests {
    private let folder = try! TemporaryFolder()
    private let time = Date(timeIntervalSince1970: 1_767_914_700)  // 2026-01-08T23:25:00Z

    /// Writes the file that each start leaves on a device's disk.
    private func write(_ text: String, for device: UUID) throws {
        let run = folder.url.appending(path: "\(device)/data/var/run")
        try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: run.appending(path: "launchd_bootstrap.plist"))
    }

    private func start(_ device: UUID, at time: Date) throws {
        try write("""
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>AbortOnUnknownIPC</key>
                <true/>
                <key>Bootstrap</key>
                <dict>
                    <key>BinaryOrderPreference</key>
                    <string>arm64</string>
                    <key>Child</key>
                    <dict>
                        <key>SIMULATOR_BOOT_TIME</key>
                        <string>\(Int(time.timeIntervalSince1970))</string>
                        <key>SIMULATOR_UDID</key>
                        <string>\(device)</string>
                    </dict>
                </dict>
            </dict>
            </plist>
            """, for: device)
    }

    /// What the client says of a device whose disk is in `folder`, when simctl prints `list`.
    private func lastStarted(_ device: UUID, in list: String = Fixtures.list) async throws -> Date? {
        let list = list.replacingOccurrences(of: #"\/Users\/me\/Library\/Developer\/CoreSimulator\/Devices"#, with: folder.url.path)
        return try #require(try await StubRunner(.out(list)).client().devices().first { $0.id == device }).lastStarted
    }

    /// The state is the same before and after a quick restart.
    @Test func eachStartChangesIt() async throws {
        try start(Fixtures.booted, at: time)
        #expect(try await lastStarted(Fixtures.booted) == time)
        try start(Fixtures.booted, at: time + 9)
        #expect(try await lastStarted(Fixtures.booted) == time + 9)
    }

    /// Xcode sets the time in simctl's list to now when somebody chooses the device to run an app on it.
    @Test(arguments: [Fixtures.list, Fixtures.listAfterShutdown]) func aDeviceThatIsChosenInXcodeDidNotStart(list: String) async throws {
        try start(Fixtures.booted, at: time)
        let chosen = list.replacingOccurrences(of: "2026-01-08T23:25:00Z", with: "2026-01-08T23:28:07Z")
        #expect(chosen != list)
        #expect(try await lastStarted(Fixtures.booted, in: chosen) == time)
    }

    @Test func aDeviceThatNeverStartedHasNone() async throws {
        #expect(try await lastStarted(Fixtures.device(5)) == nil)
        #expect(try await lastStarted(Fixtures.booted) == nil, "chosen in Xcode, or erased: simctl has a time, and the disk is new")
    }

    /// Its disk is a copy. The second clone was also chosen in Xcode, so simctl has a time for it.
    @Test(arguments: [Fixtures.device(5), Fixtures.booted]) func aCloneDidNotStartWhenItsOriginalDid(clone: UUID) async throws {
        let original = Fixtures.device(1)
        try start(original, at: time)
        try FileManager.default.copyItem(at: folder.url.appending(path: "\(original)"), to: folder.url.appending(path: "\(clone)"))
        #expect(try await lastStarted(clone, in: Fixtures.listAfterShutdown) == nil)
        #expect(try await lastStarted(original) == time)
    }

    /// The file is Apple's own, and the next Xcode may write another one.
    @Test(arguments: ["", "no property list", #"<plist version="1.0"><dict/></plist>"#])
    func aFileThatCannotBeReadIsNoReasonToListNoDevices(text: String) async throws {
        try write(text, for: Fixtures.booted)
        #expect(try await lastStarted(Fixtures.booted) == nil)
    }
}

@Suite struct BootTests {
    private let device = Fixtures.booted
    private var udid: String { device.uuidString }

    @Test func bootStartsTheDeviceAndWaitsUntilItIsReady() async throws {
        let runner = simctl { _ in .out("Monitoring boot status for iPhone 17 Pro (\(udid)).\nDevice already booted, nothing to do.\n") }
        try await runner.client().boot(device)
        #expect(runner.calls == [.init(arguments: ["bootstatus", udid, "-b"], timeout: 6), .init(arguments: .list, timeout: 4)])
    }

    /// Xcode, or another task, can boot it in the same moment. simctl calls that an error.
    @Test func aDeviceThatSomethingElseBootsIsWaitedForToo() async throws {
        let answers = Turns([CommandResult.err(Fixtures.bootedMeanwhile, exit: 149), .ok])
        let runner = simctl { _ in answers.next() }
        try await runner.client().boot(device)
        #expect(runner.commands == [["bootstatus", udid, "-b"], ["bootstatus", udid, "-b"], .list])
    }

    /// simctl says then that the start has finished.
    @Test func aDeviceThatIsShutDownWhileItStartsIsNotBooted() async {
        let runner = StubRunner { $0.command == .list ? .out(Fixtures.listAfterShutdown) : .ok }
        await #expect(throws: Simulator.Error.notBooted) { try await runner.client().boot(device) }
        #expect(runner.commands == [["bootstatus", udid, "-b"], .list], "it stays off")
    }

    @Test func allTriesToBootHaveOneTimeLimit() async {
        await #expect(throws: Simulator.Error.timedOut) {
            try await StubRunner(.err(Fixtures.bootedMeanwhile, exit: 149)).client(settings: Simulator.Settings(longTimeout: 1)).boot(device)
        }
    }

    @Test func aDeviceWhoseOSWasRemovedSaysWhyItCannotBoot() async {
        await #expect(throws: Simulator.Error.failed("Unable to boot device because we cannot determine the runtime bundle.")) {
            try await StubRunner(.err(Fixtures.noRuntime, exit: 2)).client().boot(device)
        }
    }

    @Test func shutdownStopsOneDeviceOrAll() async throws {
        let runner = StubRunner(.ok)
        try await runner.client().shutdown(device)
        try await runner.client().shutdownAll()
        #expect(runner.calls == [.init(arguments: ["shutdown", udid], timeout: 6), .init(arguments: ["shutdown", "all"], timeout: 6)])
    }

    @Test func aDeviceThatIsAlreadyShutDownIsNoError() async throws {
        try await StubRunner(.err(Fixtures.wrongState, exit: 149)).client().shutdown(device)
    }

    @Test func aRebootShutsTheDeviceDownAndBootsIt() async throws {
        let runner = simctl()
        try await runner.client().reboot(device)
        #expect(runner.commands == [["shutdown", udid], ["bootstatus", udid, "-b"], .list])
    }

    @Test func aRebootOfADeviceThatIsShutDownJustBootsIt() async throws {
        let runner = simctl { $0.command[0] == "shutdown" ? .err(Fixtures.wrongState, exit: 149) : .ok }
        try await runner.client().reboot(device)
        #expect(runner.commands.count == 3)
    }

    @Test func aDeviceThatDoesNotShutDownIsNotBooted() async {
        let runner = StubRunner(.err("it broke\n"))
        await #expect(throws: Simulator.Error.failed("it broke")) { try await runner.client().reboot(device) }
        #expect(runner.calls.count == 1)
    }

    @Test func aRebootHasOneTimeLimitForBothCommands() async {
        let runner = StubRunner { _ in
            try await Task.sleep(for: .milliseconds(700))
            return .ok
        }
        await #expect(throws: Simulator.Error.timedOut) { try await runner.client(settings: Simulator.Settings(longTimeout: 1)).reboot(device) }
        #expect(runner.calls.count == 2)
    }
}

/// What simctl says when something goes wrong.
@Suite struct FailureTests {
    private static let notes = "Note: No display specified. Defaulting to display: A632F1C8-FD9D-42E3-BC88-E8B08AABC0DE (screenID: 1, name: LCD)\n"

    @Test(arguments: [
        (Fixtures.noDevice, 148, .deviceNotFound), ("Invalid device or device pair: 11111111-2222-3333-4444-555555555555\n", 148, .deviceNotFound),
        (Fixtures.wrongState, 149, .notBooted),
        // This one exits with 0: its code, 512, is 0 once it's cut to a byte.
        (notes + """
            An error was encountered processing the command (domain=NSCocoaErrorDomain, code=512):
            The file “shots” couldn’t be saved in the folder “pictures”.
            Underlying error (domain=NSPOSIXErrorDomain, code=21):
            \tThe operation couldn’t be completed. Is a directory
            \tIs a directory

            """, 0, .failed("The file “shots” couldn’t be saved in the folder “pictures”.")),
        (notes + """
            Error starting video recorder: Error Domain=NSPOSIXErrorDomain Code=16 "Resource busy" UserInfo={NSLocalizedFailureReason=A recording is already in progress}.
            An error was encountered processing the command (domain=NSPOSIXErrorDomain, code=16):
            The operation couldn’t be completed. A recording is already in progress
            A recording is already in progress

            """, 16, .failed("The operation couldn’t be completed. A recording is already in progress")),
        ("Invalid file type: heic. Supported types: PNG, BMP, TIFF, JPEG\nSet up a device IO operation.\nUsage: simctl io <device> <operation> <arguments>\n", 117,
            .failed("Invalid file type: heic. Supported types: PNG, BMP, TIFF, JPEG")),
        (notes, 7, .failed("simctl stopped with code 7")), ("", 9, .failed("simctl stopped with code 9")),
    ] as [(String, Int32, Simulator.Error)])
    func itIsReadFromSimctlsWords(stderr: String, exitCode: Int32, error: Simulator.Error) {
        #expect(throws: error) { try CommandResult.err(stderr, exit: exitCode).successful() }
    }

    @Test func notesAreNoFailure() throws {
        let result = CommandResult.err(Self.notes + "Wrote screenshot to: /tmp/a.png\n", exit: 0)
        #expect(try result.successful() == result)
    }
}
