import Foundation

struct ADBDevices: Android.DevicesClient {
    var adb: ADB

    func list() async throws(Android.Error) -> [Android.Device] {
        try await withAndroidErrors { try await adb.devices() }
    }

    func info(of device: Android.Device) async throws(Android.Error) -> Android.DeviceInfo {
        try await withAndroidErrors {
            let properties = ["ro.build.version.release", "ro.build.version.sdk", "ro.product.manufacturer", "ro.product.model"]
            let result = try await adb.shell(properties.map { "getprop \($0)" }.joined(separator: "; "), on: device).successful()
            // One line each, and an empty one for a property that the device doesn't have.
            let values = String(decoding: result.stdout, as: UTF8.self).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
            guard values.count >= 4, let apiLevel = Int(values[1]) else { throw Android.Error.failed("The device didn't say which Android it runs") }
            return Android.DeviceInfo(androidVersion: values[0], apiLevel: apiLevel, manufacturer: values[2], model: values[3])
        }
    }

    func waitUntilBooted(_ device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            try await withTimeLimit(adb.settings.bootTimeout) { try await adb.waitUntilBooted(device) }
        }
    }

    func reboot(_ device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            try await withTimeLimit(adb.settings.bootTimeout) {
                // Until it goes down, the old Android still says that it has finished starting. Every start has an ID of
                // its own.
                let bootID = "cat /proc/sys/kernel/random/boot_id"
                let old = try await adb.shell(bootID, on: device).successful()
                // adb stays connected until the device is down.
                _ = try await adb.run(["reboot"], on: device, timeout: adb.settings.bootTimeout).successful()
                try await adb.wait(for: device, toAnswer: "\(bootID); getprop sys.boot_completed") {
                    !$0.hasPrefix(old.text) && $0.hasSuffix("\n1")
                }
            }
        }
    }

    func enableRoot(on device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            try await withTimeLimit(adb.settings.timeout) {
                // adb exits with 0 when the device refuses, too: only its words tell.
                let answer = try await adb.run(["root"], on: device).successful().text
                if answer.contains("already running as root") { return }
                guard answer.isEmpty || answer.contains("restarting") else { throw Android.Error.rootRefused }
                try await adb.wait(for: device, toAnswer: "id -u") { $0 == "0" }
            }
        }
    }
}

extension ADB {
    /// Every device adb lists, each emulator with the AVD it runs.
    func devices() async throws -> [Android.Device] {
        var devices = try await devicesWithoutNames()
        for (index, device) in devices.enumerated() where device.isEmulator {
            var name: String?
            do {
                // The console mostly answers at once. A stuck emulator shouldn't hold up the list.
                name = try await avdName(at: device.serial, timeout: min(settings.timeout, 5))
            } catch let error where !(error is CancellationError) {
                // It's starting, stopping or busy.
            }
            devices[index] = Android.Device(serial: device.serial, state: device.state, isEmulator: true, avdName: name, model: device.model)
        }
        return devices
    }

    /// Every device adb lists. Asks adb only, not the emulators.
    func devicesWithoutNames() async throws -> [Android.Device] {
        let result = try await run(["devices", "-l"]).successful()
        // adb's notes about its server may come first.
        return result.text.split(whereSeparator: \.isNewline).drop { !$0.hasPrefix("List of devices") }.dropFirst().compactMap(Self.device)
    }

    /// Throws `notFound` when another emulator has the port of this one by now. The serial of an emulator, such as
    /// "emulator-5554", is only its port, and the next emulator takes the first free one.
    ///
    /// An emulator that doesn't answer gets no command. It may be the right one, and busy, so it has as long as for a quick
    /// command. But it can also be another one that is starting. On a busy Mac, that one can be silent for seconds, also when
    /// adb lists it as online already, and it does later what it was told by then.
    func checkAVD(of device: Android.Device, timeout: TimeInterval? = nil) async throws {
        guard device.isEmulator, let name = device.avdName else { return }
        do {
            if try await avdName(at: device.serial, timeout: min(timeout ?? settings.timeout, settings.timeout)) == name { return }
        } catch CommandError.timedOut {
            // One that has just started has its port before adb lists it.
            if let listed = try await devicesWithoutNames().first(where: { $0.serial == device.serial }) {
                throw listed.state == .online ? CommandError.timedOut : Android.Error.notReady(listed.state)
            }
        }
        throw Android.Error.notFound
    }

    /// The AVD of the emulator that has this serial now. nil when its console closes without an answer.
    private func avdName(at serial: String, timeout: TimeInterval) async throws -> String? {
        try Self.consoleLines(of: try await run(["-s", serial, "emu", "avd", "name"], timeout: timeout)).first
    }

    /// Reads a line such as "emulator-5554          device product:… model:sdk_gphone64_arm64 device:… transport_id:1".
    private static func device(inLine line: Substring) -> Android.Device? {
        let words = line.split(separator: " ")
        guard words.count >= 2 else { return nil }
        // The serial of a phone on Wi-Fi can have spaces, so the state is the first word after it that is one.
        let index = words.indices.dropFirst().first { states.contains(String(words[$0])) } ?? 1
        let serial = words[..<index].joined(separator: " ")
        let state: Android.Device.State = switch words[index] {
        case "device": .online
        case "offline": .offline
        case "unauthorized": .unauthorized
        case let other: .other(String(other))
        }
        return Android.Device(
            serial: serial, state: state, isEmulator: serial.hasPrefix("emulator-"), avdName: nil,
            model: words[index...].first { $0.hasPrefix("model:") }.map { String($0.dropFirst("model:".count)) }
        )
    }

    private static let states: Set = [
        "device", "offline", "unauthorized", "authorizing", "connecting", "bootloader", "recovery", "rescue", "sideload", "host", "detached",
    ]
}
