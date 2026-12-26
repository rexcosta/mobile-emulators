import Foundation
import Testing
@testable import AndroidWrapper

@Suite struct DevicesListTests {
    private func list(_ text: String, avdName: CommandResult = .out("Pixel_9_API_36\r\nOK\r\n")) async throws -> [Android.Device] {
        try await StubRunner(avd: nil) { $0.command == ["devices", "-l"] ? .out(text) : avdName }.client().devices.list()
    }

    @Test func emulatorsAndPhonesAreRead() async throws {
        let runner = StubRunner(avd: nil) { call in
            call.command == ["devices", "-l"] ? .out("""
                List of devices attached
                emulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1
                R5CT10ABCDE            device usb:1-1 product:shiba model:Pixel_8 device:shiba transport_id:2


                """) : .out("Pixel_9_API_36\r\nOK\r\n")
        }
        #expect(try await runner.client().devices.list() == [.emulator, .phone])
        // Only the emulator is asked for its AVD.
        #expect(runner.calls.map(\.arguments) == [["devices", "-l"], ["-s", "emulator-5554", "emu", "avd", "name"]])
    }

    @Test(arguments: [
        ("offline", .offline), ("unauthorized", .unauthorized), ("recovery", .other("recovery")), ("authorizing", .other("authorizing")), ("new-state", .other("new-state")),
    ] as [(String, Android.Device.State)])
    func eachStateIsRead(word: String, state: Android.Device.State) async throws {
        let devices = try await list("List of devices attached\nR5CT10ABCDE            \(word) usb:1-1 transport_id:2\n")
        #expect(devices == [Android.Device(serial: "R5CT10ABCDE", state: state, isEmulator: false, avdName: nil, model: nil)])
    }

    @Test func aSerialCanHaveSpaces() async throws {
        let devices = try await list("List of devices attached\nadb-R5CT10ABCDE-x1Yz2a (2)._adb-tls-connect._tcp device product:shiba model:Pixel_8 device:shiba transport_id:7\n")
        #expect(devices.map(\.serial) == ["adb-R5CT10ABCDE-x1Yz2a (2)._adb-tls-connect._tcp"])
        #expect(devices.map(\.state) == [.online])
    }

    @Test func noDevicesAndAdbsOwnNotesGiveAnEmptyList() async throws {
        #expect(try await list("* daemon not running; starting now at tcp:5037\n* daemon started successfully\nList of devices attached\n\n") == [])
    }

    @Test func anEmulatorThatDoesNotSayItsAVDIsStillListed() async throws {
        let text = "List of devices attached\nemulator-5554          offline transport_id:1\n"
        let expected = [Android.Device(serial: "emulator-5554", state: .offline, isEmulator: true, avdName: nil, model: nil)]
        #expect(try await list(text, avdName: .err("error: could not connect to TCP port 5554: Connection refused\n")) == expected)
        #expect(try await list(text, avdName: .out("KO: unknown command, try 'help'\r\n")) == expected)
    }

    @Test func anEmulatorThatIsStuckDoesNotHoldUpTheListForLong() async throws {
        let runner = StubRunner(avd: nil) { call in
            guard call.command.first == "devices" else { throw CommandError.timedOut }
            return .out("List of devices attached\nemulator-5554          device model:sdk_gphone64_arm64 transport_id:1\n")
        }
        #expect(try await runner.client(settings: .defaults).devices.list().map(\.avdName) == [nil])
        #expect(runner.calls.map(\.timeout) == [30, 5])
    }

    @Test func aCancelWhileAnEmulatorIsAskedIsNotTakenForNoName() async {
        let runner = StubRunner(avd: nil) { call in
            guard call.command.first == "devices" else { throw CancellationError() }
            return .out("List of devices attached\nemulator-5554          device transport_id:1\n")
        }
        await #expect(throws: Android.Error.cancelled) { try await runner.client().devices.list() }
    }

    @Test func aServerThatDoesNotStartSaysWhy() async {
        await #expect(throws: Android.Error.failed("cannot connect to daemon at tcp:5037: Connection refused")) {
            try await StubRunner(.err("* daemon not running; starting now at tcp:5037\ncannot connect to daemon at tcp:5037: Connection refused\n")).client().devices.list()
        }
    }
}

@Suite struct DeviceInfoTests {
    @Test func itComesFromTheProperties() async throws {
        let runner = StubRunner(.out("15\n35\nGoogle\nPixel 8\n"))
        #expect(try await runner.client().devices.info(of: .phone) == Android.DeviceInfo(androidVersion: "15", apiLevel: 35, manufacturer: "Google", model: "Pixel 8"))
        #expect(runner.shellLines == ["getprop ro.build.version.release; getprop ro.build.version.sdk; getprop ro.product.manufacturer; getprop ro.product.model"])
    }

    @Test func anAnswerWithoutAnAPILevelIsAnError() async {
        await #expect(throws: Android.Error.failed("The device didn't say which Android it runs")) {
            try await StubRunner(.out("\n\n\n\n")).client().devices.info(of: .phone)
        }
    }
}

@Suite struct BootTests {
    @Test func aBootedDeviceReturnsAtOnce() async throws {
        let runner = StubRunner(.out("1\n"))
        try await runner.client(settings: .defaults).devices.waitUntilBooted(.emulator)
        #expect(runner.shellLines == ["getprop sys.boot_completed"])
        // A device that starts may never answer a command: it's asked again after 10 seconds.
        #expect(runner.calls.map(\.timeout) == [10])
    }

    @Test func aDeviceMayBeGoneForAMomentWhileItStarts() async throws {
        let gone = CommandResult.err("error: device 'emulator-5554' not found\n")
        let answers = Turns(Array(repeating: gone, count: 9) + [.out("\n")] + Array(repeating: gone, count: 9) + [.out("1\n")])
        try await StubRunner { _ in answers.next() }.client().devices.waitUntilBooted(.emulator)
        // Ten times in a row is too long.
        let runner = StubRunner(gone)
        await #expect(throws: Android.Error.notFound) { try await runner.client().devices.waitUntilBooted(.emulator) }
        #expect(runner.calls.count == 10)
    }

    @Test func anotherEmulatorThatTakesThePortDuringTheWaitIsNotTheOne() async {
        let names = Turns(["Pixel_9_API_36", "Medium_Phone"])
        let runner = StubRunner(avd: nil) { $0.command == .avdName ? .out("\(names.next())\r\nOK\r\n") : .out("0\n") }
        await #expect(throws: Android.Error.notFound) { try await runner.client().devices.waitUntilBooted(.emulator) }
        #expect(runner.shellLines.count == 1, "the other one isn't asked whether it has started")
    }

    @Test func itWaitsWhileTheDeviceIsOfflineOrStarting() async throws {
        let runner = StubRunner(.err("error: device offline\n"), .err("error: device still connecting\n"), .err("error: closed\n"), .out("\n"), .out("0\n"), .out("1\n"))
        try await runner.client().devices.waitUntilBooted(.emulator)
        #expect(runner.calls.count == 6)
    }

    @Test func anAnswerThatTakesTooLongIsAskedForAgain() async throws {
        let turns = Turns([true, false])
        try await StubRunner { _ in if turns.next() { throw CommandError.timedOut } else { .out("1\n") } }.client().devices.waitUntilBooted(.emulator)
    }

    @Test func aPhoneThatHasNotAllowedThisMacThrowsAtOnce() async {
        await #expect(throws: Android.Error.notReady(.unauthorized)) {
            try await StubRunner(.err("error: device unauthorized.\nThis adb server's $ADB_VENDOR_KEYS is not set\n")).client().devices.waitUntilBooted(.phone)
        }
    }

    @Test func anEmulatorMayBeUnauthorizedUntilItHasStarted() async throws {
        let runner = StubRunner(.err("error: device unauthorized.\nThis adb server's $ADB_VENDOR_KEYS is not set\n"), .out("1\n"))
        try await runner.client().devices.waitUntilBooted(.emulator)
    }

    @Test func itGivesUpAtTheBootTimeLimit() async {
        let start = ContinuousClock.now
        await #expect(throws: Android.Error.timedOut) {
            try await StubRunner(.out("\n")).client(settings: Android.Settings(bootTimeout: 1)).devices.waitUntilBooted(.emulator)
        }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func aRebootWaitsForAnotherBootNotForTheOldOne() async throws {
        let answers = Turns<CommandResult>([
            .out("aaaa\n"), .ok,                      // the boot ID now, and the reboot
            .out("aaaa\n1\n"),                        // still the old Android, on its way down
            .err("error: device offline\n"), .err("error: device 'emulator-5554' not found\n"),
            .out("bbbb\n\n"), .out("bbbb\n1\n"),      // the new one: starting, then ready
        ])
        let runner = StubRunner { _ in answers.next() }
        try await runner.client().devices.reboot(.emulator)
        #expect(runner.commands[1] == ["reboot"])
        #expect(runner.shellLines.first == "cat /proc/sys/kernel/random/boot_id")
        #expect(runner.shellLines.last == "cat /proc/sys/kernel/random/boot_id; getprop sys.boot_completed")
        #expect(runner.calls.count == 7)
    }
}

@Suite struct RootTests {
    @Test(arguments: ["adbd cannot run as root in production builds\n", "ADB Root access is disabled by system setting - enable in Settings -> System -> Developer options\n"])
    func aReleaseBuildRefusesThoughAdbExitsWithZero(answer: String) async {
        await #expect(throws: Android.Error.rootRefused) { try await StubRunner(.out(answer)).client().devices.enableRoot(on: .phone) }
    }

    @Test func aDeviceThatIsRootAlreadyIsDone() async throws {
        let runner = StubRunner(.out("adbd is already running as root\n"))
        try await runner.client().devices.enableRoot(on: .emulator)
        #expect(runner.commands == [["root"]])
    }

    @Test func itWaitsUntilAdbIsBackAsRoot() async throws {
        let runner = StubRunner(.out("restarting adbd as root\n"), .err("error: device 'emulator-5554' not found\n"), .out("2000\n"), .out("0\n"))
        try await runner.client().devices.enableRoot(on: .emulator)
        #expect(runner.shellLines == ["id -u", "id -u", "id -u"])
    }
}
