import Foundation

struct ADBEmulators: Android.EmulatorsClient {
    var adb: ADB
    var avdInfo: @Sendable (String) -> AVDInfo
    var isRunning: @Sendable (pid_t) -> Bool

    func list() async throws(Android.Error) -> [Android.VirtualDevice] {
        try await withAndroidErrors {
            let names = try await avdNames(of: try emulatorTool())
            let running = try await adb.devices()
            return names.map { name in
                let info = avdInfo(name)
                return Android.VirtualDevice(
                    name: name, displayName: info.displayName, apiLevel: info.apiLevel, hasGooglePlay: info.hasGooglePlay,
                    emulator: running.first { $0.avdName == name }
                )
            }
        }
    }

    func start(_ name: String, options: Android.StartOptions) async throws(Android.Error) -> Android.Device {
        try await withAndroidErrors {
            let tool = try emulatorTool()
            guard try await avdNames(of: tool).contains(name) else { throw Android.Error.notFound }

            let log = FileManager.default.temporaryDirectory.appending(path: "AndroidWrapper-emulator-\(UUID().uuidString).log")
            // The emulator goes on writing to it, and the space is freed when it stops.
            defer { try? FileManager.default.removeItem(at: log) }

            return try await withTimeLimit(adb.settings.bootTimeout) {
                var process: pid_t?
                while true {
                    if let emulator = try await adb.devices().first(where: { $0.avdName == name }) {
                        if emulator.state == .online, try await adb.hasBooted(emulator) { return emulator }
                    } else if process.map(isRunning) != true {
                        if process != nil, let words = Self.failure(in: log) { throw Android.Error.failed(words) }
                        process = try await launch(name, options: options, with: tool, log: log)
                    }
                    try await Task.sleep(for: adb.pollInterval)
                }
            }
        }
    }

    func shutDown(_ emulator: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            // It may save its state first, for the next quick boot.
            try await withTimeLimit(adb.settings.longTimeout) {
                _ = try await adb.console(["kill"], of: emulator)
                while try await adb.devicesWithoutNames().contains(where: { $0.serial == emulator.serial }) {
                    try await Task.sleep(for: adb.pollInterval)
                }
            }
        }
    }

    func snapshots(of emulator: Android.Device) async throws(Android.Error) -> [String] {
        try await withAndroidErrors { try await snapshotNames(of: emulator) }
    }

    func saveSnapshot(_ name: String, of emulator: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            // The console splits a command at spaces, and a new line starts another command.
            guard Self.isName(name) else { throw Android.Error.failed(#"A snapshot's name has only letters, digits, ".", "_" and "-""#) }
            _ = try await adb.console(["avd", "snapshot", "save", name], of: emulator, timeout: adb.settings.longTimeout)
        }
    }

    func loadSnapshot(_ name: String, on emulator: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            guard try await snapshotNames(of: emulator).contains(name) else { throw Android.Error.notFound }
            try await withTimeLimit(adb.settings.bootTimeout) {
                _ = try await adb.console(["avd", "snapshot", "load", name], of: emulator, timeout: adb.settings.bootTimeout)
                // adb loses the device for a moment: its connection belongs to the state from before.
                try await adb.waitUntilBooted(emulator)
            }
        }
    }

    func deleteSnapshot(_ name: String, of emulator: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            // The emulator says "OK" for a snapshot that isn't there, too.
            guard try await snapshotNames(of: emulator).contains(name) else { throw Android.Error.notFound }
            _ = try await adb.console(["avd", "snapshot", "delete", name], of: emulator, timeout: adb.settings.longTimeout)
        }
    }
}

extension ADBEmulators {
    private func emulatorTool() throws -> URL {
        let tools = adb.locateTools()
        guard tools.adb != nil else { throw Android.Error.adbMissing }
        guard let emulator = tools.emulator else { throw Android.Error.emulatorMissing }
        return emulator
    }

    private func avdNames(of tool: URL) async throws -> [String] {
        let result = try await adb.runner.run(tool.path, ["-list-avds"], timeout: adb.settings.timeout)
        guard result.exitCode == 0 else {
            throw Android.Error.failed(Self.words(inLog: result.text + "\n" + result.stderr) ?? ADB.words(of: result))
        }
        // Lines of the emulator's log can be among them.
        return result.text.split(whereSeparator: \.isNewline).map(String.init).filter(Self.isName)
    }

    /// Starts the emulator as a program of its own, and gives its process ID.
    private func launch(_ name: String, options: Android.StartOptions, with tool: URL, log: URL) async throws -> pid_t {
        var arguments = ["-avd", name]
        if !options.showsWindow { arguments.append("-no-window") }
        if options.coldBoot { arguments.append("-no-snapshot-load") }
        if options.wipesData { arguments.append("-wipe-data") }
        arguments += options.extraArguments

        // The shell ends at once and leaves the emulator behind, so nothing that happens to this call or to the app
        // reaches it. The line never changes: what comes from the app is passed next to it.
        let line = #""$@" >"$0" 2>&1 & echo $!"#
        let result = try await adb.runner.run("/bin/sh", ["-c", line, log.path, tool.path] + arguments, timeout: adb.settings.timeout).successful()
        guard let process = pid_t(result.text) else { throw Android.Error.failed("The emulator could not be started") }
        return process
    }

    /// Why an emulator stopped before Android had started. nil when it did because another one has the AVD, and it's worth
    /// another try: that one is starting, and adb will list it, or it's stopping.
    private static func failure(in log: URL) -> String? {
        let text = (try? String(decoding: Data(contentsOf: log), as: UTF8.self)) ?? ""
        if text.contains("multiple emulators with the same AVD") { return nil }
        return words(inLog: text) ?? "The emulator stopped before Android had started"
    }

    /// The errors in the emulator's log, or else its last line that isn't part of the log, such as one of the system.
    private static func words(inLog text: String) -> String? {
        var errors: [String] = []
        var other: String?
        for line in text.split(whereSeparator: \.isNewline) {
            // "ERROR        | Unknown AVD name [Pixel], use -list-avds to see valid list."
            let parts = line.split(separator: "|", maxSplits: 1)
            if parts.count == 2, let level = parts[0].split(separator: " ").first(where: { levels.contains(String($0)) }) {
                if level == "ERROR" || level == "FATAL" { errors.append(parts[1].trimmingCharacters(in: .whitespaces)) }
            } else if line.hasPrefix("PANIC: ") {
                errors.append(String(line.dropFirst("PANIC: ".count)))
            } else {
                other = String(line)
            }
        }
        return errors.isEmpty ? other : errors.suffix(5).joined(separator: "\n")
    }

    private static let levels: Set = ["VERBOSE", "DEBUG", "INFO", "USER_INFO", "WARNING", "USER_WARNING", "ERROR", "FATAL"]

    private func snapshotNames(of emulator: Android.Device) async throws -> [String] {
        let lines = try await adb.console(["avd", "snapshot", "list"], of: emulator)
        // Under "ID  TAG  VM SIZE …". A second table can follow, of snapshots that are damaged.
        let rows = lines.drop { !$0.hasPrefix("ID ") }.dropFirst().prefix { !$0.hasPrefix("List of") }
        return rows.compactMap { row in
            let columns = row.split(separator: " ")
            return columns.count > 1 ? String(columns[1]) : nil
        }
    }

    /// Whether an AVD or a snapshot can have this name.
    private static func isName(_ text: String) -> Bool { text.isMade(of: "._-") }
}
