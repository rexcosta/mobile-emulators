import Foundation
import Testing
@testable import AndroidWrapper

/// Stands in for adb and the emulator: answers each command, and records it.
///
/// Before each command on an emulator, the client asks the one at that port for its AVD. The stub answers that with `avd`, and
/// doesn't record it, so that a test sees its own commands only. When `avd` is nil, that question is a command like any other.
final class StubRunner: CommandRunner, @unchecked Sendable {
    struct Call: Equatable, Sendable {
        var executable: String
        var arguments: [String]
        var timeout: TimeInterval

        /// What adb or the emulator is asked to do: without the device, and without the /bin/sh that starts it, whose own
        /// arguments are "-c", its line, a name and the program.
        var command: [String] {
            var rest = executable == "/bin/sh" ? arguments.dropFirst(4) : arguments[...]
            if rest.first == "-s" { rest = rest.dropFirst(2) }
            return Array(rest)
        }
        /// The line for the device's shell; nil for another command.
        var shell: String? { command.first == "shell" ? command.last : nil }
    }

    typealias ErrorLine = @Sendable (String) -> Void

    private let lock = NSLock()
    private var recorded: [Call] = []
    private let avd: String?
    private let answer: @Sendable (Call, @escaping ErrorLine) async throws -> CommandResult

    init(avd: String? = Android.Device.emulator.avdName, answer: @escaping @Sendable (Call, @escaping ErrorLine) async throws -> CommandResult) {
        self.avd = avd
        self.answer = answer
    }
    convenience init(avd: String? = Android.Device.emulator.avdName, _ answer: @escaping @Sendable (Call) async throws -> CommandResult) {
        self.init(avd: avd) { call, _ in try await answer(call) }
    }
    /// Answers in turn, one per command, then the last one again and again.
    convenience init(avd: String? = Android.Device.emulator.avdName, _ answers: CommandResult...) {
        let turns = Turns(answers)
        self.init(avd: avd) { _ in turns.next() }
    }

    var calls: [Call] { lock.withLock { recorded } }
    var commands: [[String]] { calls.map(\.command) }
    var shellLines: [String] { calls.compactMap(\.shell) }

    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping ErrorLine
    ) async throws -> CommandResult {
        let call = Call(executable: executable, arguments: arguments, timeout: timeout)
        if let avd, call.command == .avdName { return .out("\(avd)\r\nOK\r\n") }
        lock.withLock { recorded.append(call) }
        return try await answer(call, onErrorLine)
    }

    /// The client of an app, over this stub: adb and the emulator are in /sdk, and loops don't wait.
    func client(
        settings: Android.Settings = .short, tools: Android.Tools = .inSDK, avdInfo: @escaping @Sendable (String) -> AVDInfo = { _ in AVDInfo() },
        isRunning: @escaping @Sendable (pid_t) -> Bool = { _ in true }
    ) -> CommandLineClient {
        var client = CommandLineClient(adb: ADB(runner: self, settings: settings, locateTools: { tools }, pollInterval: .milliseconds(1)))
        client.avdInfo = avdInfo
        client.isRunning = isRunning
        return client
    }
}

extension [String] {
    /// The question to an emulator which AVD it runs.
    static let avdName = ["emu", "avd", "name"]
}

/// Gives its values in turn, then the last one again and again.
final class Turns<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Value]
    init(_ values: [Value]) { self.values = values }
    func next() -> Value { lock.withLock { values.count > 1 ? values.removeFirst() : values[0] } }
}

/// Waits until something has happened, and at most 10 seconds: a test never hangs.
func eventually(_ what: Comment, _ hasHappened: () throws -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(10)
    while try !hasHappened() {
        guard ContinuousClock.now < end else {
            Issue.record(what)
            throw CancellationError()
        }
        try await Task.sleep(for: .milliseconds(2))
    }
}

/// Holds a command until it is opened, as a recording runs until it is stopped.
final class Gate: Sendable {
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation
    init() { (stream, continuation) = AsyncStream.makeStream() }
    func open() { continuation.finish() }
    func wait() async throws {
        for await _ in stream {}
        try Task.checkCancellation()
    }
}

extension CommandResult {
    static func out(_ text: String, exit: Int32 = 0) -> Self { Self(exitCode: exit, stdout: Data(text.utf8)) }
    static func err(_ text: String, exit: Int32 = 1) -> Self { Self(exitCode: exit, stderr: text) }
    static let ok = Self(exitCode: 0)
}

extension Android.Settings {
    /// Each limit another one, to tell them apart, and short: a test that waits in vain fails soon.
    static let short = Android.Settings(timeout: 4, bootTimeout: 5, longTimeout: 6)
}

extension Android.Tools {
    static let inSDK = Android.Tools(adb: URL(filePath: "/sdk/platform-tools/adb"), emulator: URL(filePath: "/sdk/emulator/emulator"))
}

extension Android.Device {
    static let emulator = Android.Device(serial: "emulator-5554", state: .online, isEmulator: true, avdName: "Pixel_9_API_36", model: "sdk_gphone64_arm64")
    static let phone = Android.Device(serial: "R5CT10ABCDE", state: .online, isEmulator: false, avdName: nil, model: "Pixel_8")
}

/// A folder for one test, deleted with this value.
final class TemporaryFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(path: "AndroidWrapperTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    func file(_ name: String, _ text: String? = nil) throws -> URL {
        let file = url.appending(path: name)
        if let text { try Data(text.utf8).write(to: file) }
        return file
    }
}
