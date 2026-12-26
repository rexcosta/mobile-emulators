import Foundation

/// Runs adb, and says in an `Android.Error` when the trouble is the device itself.
struct ADB: Sendable {
    var runner: any CommandRunner
    var settings: Android.Settings
    /// Looks at the disk each time: the tools may be installed while the app runs.
    var locateTools: @Sendable () -> Android.Tools
    /// How long to wait before asking a device again.
    var pollInterval: Duration = .milliseconds(500)
    /// The app: `runForThisApp` ends its command when this process is gone.
    var appProcess: pid_t = getpid()

    /// Runs one adb command on a device, such as `["install", "-r", "/tmp/app.apk"]`. A device that adb can't use throws
    /// `notReady` or `notFound`. Any other failure comes back in the result: what it means depends on the command.
    func run(_ arguments: [String], on device: Android.Device, timeout: TimeInterval? = nil) async throws -> CommandResult {
        try await checkAVD(of: device, timeout: timeout)
        return try await run(["-s", device.serial] + arguments, timeout: timeout)
    }

    /// Runs one adb command as it is, such as `["devices", "-l"]`.
    func run(_ arguments: [String], timeout: TimeInterval? = nil) async throws -> CommandResult {
        guard let adb = locateTools().adb else { throw Android.Error.adbMissing }
        let result = try await runner.run(adb.path, arguments, timeout: timeout ?? settings.timeout)
        if result.exitCode != 0, let error = Self.deviceError(in: result.stderr) { throw error }
        return result
    }

    /// Runs one line in the device's shell. Android's shell splits the line itself, so whatever comes from the app has to
    /// be `quoted`. Exit codes and errors of their own came with Android 7.
    func shell(_ line: String, on device: Android.Device, timeout: TimeInterval? = nil) async throws -> CommandResult {
        try await run(["shell", line], on: device, timeout: timeout)
    }

    /// Sends a command to an emulator's console, and gives the lines of its answer. adb exits with 0 even when the
    /// emulator refuses, and prints a line that starts with "KO:".
    func console(_ command: [String], of emulator: Android.Device, timeout: TimeInterval? = nil) async throws -> [String] {
        guard emulator.isEmulator else { throw Android.Error.notAnEmulator }
        return try Self.consoleLines(of: try await run(["emu"] + command, on: emulator, timeout: timeout))
    }

    static func consoleLines(of result: CommandResult) throws -> [String] {
        var lines = result.text.split(whereSeparator: \.isNewline).map(String.init)
        if let refusal = lines.first(where: { $0.hasPrefix("KO:") }) {
            throw Android.Error.failed(refusal.dropFirst(3).trimmingCharacters(in: .whitespaces))
        }
        _ = try result.successful()
        if lines.last?.hasPrefix("OK") == true { lines.removeLast() }
        return lines
    }
}

extension CommandResult {
    /// This result, unless the command failed: then its words are thrown.
    func successful() throws(Android.Error) -> CommandResult {
        guard exitCode == 0 else { throw .failed(ADB.words(of: self)) }
        return self
    }
}

// MARK: Waiting

extension ADB {
    /// Waits until Android has finished starting. The time limit is the caller's.
    func waitUntilBooted(_ device: Android.Device) async throws {
        try await wait(for: device, patience: 10, toAnswer: Self.bootCompleted) { $0 == "1" }
    }

    /// Whether Android has finished starting, by now. It hasn't when adb doesn't list the device any more.
    func hasBooted(_ device: Android.Device) async throws -> Bool {
        do { return try await ask(device, Self.bootCompleted) { $0 == "1" } } catch Android.Error.notFound { return false }
    }

    /// Runs `line` in the device's shell until it gives the right answer. A device that starts or stops can be gone from
    /// adb's list for a moment: `notFound` is thrown when it's missing `patience` times in a row. The time limit is the
    /// caller's.
    func wait(for device: Android.Device, patience: Int = .max, toAnswer line: String, _ isRight: (String) -> Bool) async throws {
        var misses = 0
        while true {
            do {
                if try await ask(device, line, isRight) { return }
                misses = 0
            } catch Android.Error.notFound where misses + 1 < patience {
                misses += 1
            }
            try await Task.sleep(for: pollInterval)
        }
    }

    private static let bootCompleted = "getprop sys.boot_completed"

    /// Whether the device gives the right answer now. It doesn't while adb can't reach it.
    private func ask(_ device: Android.Device, _ line: String, _ isRight: (String) -> Bool) async throws -> Bool {
        do {
            // A device that starts may take a command and never answer it: asking again is better than waiting.
            let result = try await shell(line, on: device, timeout: min(settings.timeout, 10))
            return result.exitCode == 0 && isRight(result.text)
        } catch Android.Error.notReady(.unauthorized) where !device.isEmulator {
            // Only the person who holds the phone can change that. An emulator may only be starting.
            throw Android.Error.notReady(.unauthorized)
        } catch Android.Error.notReady, CommandError.timedOut {
            return false
        }
    }
}

// MARK: The device's shell, and adb's words

extension ADB {
    /// An argument for the device's shell: as it is when it's a plain word, and in single quotes otherwise.
    static func quoted(_ argument: String) -> String {
        if argument.isMade(of: "/._-:=@%+,") { return argument }
        // By scalar: Swift takes a "'" and an accent after it for one character, which isn't "'".
        var quoted = "'"
        for scalar in argument.unicodeScalars {
            if scalar == "'" { quoted += #"'\''"# } else { quoted.unicodeScalars.append(scalar) }
        }
        return quoted + "'"
    }

    /// The words of a failed command, for people: its first line that says what went wrong, without adb's prefixes.
    static func words(of result: CommandResult) -> String {
        let lines = result.stderr.split(whereSeparator: \.isNewline) + result.text.split(whereSeparator: \.isNewline)
        guard var words = lines.first(where: { line in !notes.contains(where: line.hasPrefix) }) else {
            return "The command failed with code \(result.exitCode)"
        }
        for prefix in ["adb: ", "error: ", "ERROR: "] where words.hasPrefix(prefix) { words = words.dropFirst(prefix.count) }
        return String(words)
    }

    /// How lines begin that aren't what went wrong.
    private static let notes = ["* daemon", "adb server version", "adb: warning:", "Exception occurred while"]

    /// What adb itself says of a device it can't use, such as "error: device offline"; nil for anything else. Some
    /// commands put more before it: "adb: error: failed to get feature set: device offline".
    private static func deviceError(in stderr: String) -> Android.Error? {
        for line in stderr.split(whereSeparator: \.isNewline) where line.hasPrefix("error: ") || line.hasPrefix("adb: ") {
            if line.hasSuffix("device offline") { return .notReady(.offline) }
            if line.hasSuffix("device unauthorized.") { return .notReady(.unauthorized) }
            for word in ["authorizing", "connecting"] where line.hasSuffix("device still \(word)") { return .notReady(.other(word)) }
            if line.contains("device '"), line.hasSuffix("' not found") { return .notFound }
            // The console of an emulator that isn't there any more.
            if line.hasPrefix("error: could not connect to TCP port") { return .notFound }
        }
        return nil
    }
}

extension String {
    /// Whether it has only ASCII letters, digits and these other characters, and at least one.
    func isMade(of others: String) -> Bool {
        !isEmpty && unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || others.unicodeScalars.contains($0)
        }
    }
}
