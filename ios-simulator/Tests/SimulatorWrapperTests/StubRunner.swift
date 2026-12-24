import Foundation
@testable import SimulatorWrapper

/// Stands in for simctl: answers each command, and records it.
final class StubRunner: CommandRunner, @unchecked Sendable {
    struct Call: Equatable, Sendable {
        var executable = "/Xcode/simctl"
        var arguments: [String]
        var timeout: TimeInterval
        var stop = StopSignal.terminate

        /// What simctl is asked to do: without the /bin/sh that starts a recorder, whose own arguments are "-c", its line,
        /// the app's process and the program.
        var command: [String] { Array(executable == "/bin/sh" ? arguments.dropFirst(4) : arguments[...]) }
    }

    typealias ErrorLine = @Sendable (String) -> Void

    private let lock = NSLock()
    private var recorded: [Call] = []
    private let answer: @Sendable (Call, @escaping ErrorLine) async throws -> CommandResult

    init(answer: @escaping @Sendable (Call, @escaping ErrorLine) async throws -> CommandResult) { self.answer = answer }
    convenience init(_ answer: @escaping @Sendable (Call) async throws -> CommandResult) { self.init { call, _ in try await answer(call) } }
    /// Answers in turn, one per command, then the last one again and again.
    convenience init(_ answers: CommandResult...) {
        let turns = Turns(answers)
        self.init { _ in turns.next() }
    }

    var calls: [Call] { lock.withLock { recorded } }
    var commands: [[String]] { calls.map(\.command) }

    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, stop: StopSignal, onErrorLine: @escaping ErrorLine
    ) async throws -> CommandResult {
        let call = Call(executable: executable, arguments: arguments, timeout: timeout, stop: stop)
        lock.withLock { recorded.append(call) }
        return try await answer(call, onErrorLine)
    }

    /// The client of an app, over this stub, on a Mac that has Xcode unless `simctl` is nil.
    func client(settings: Simulator.Settings = .short, simctl: String? = "/Xcode/simctl") -> SimctlCommandLine {
        SimctlCommandLine(runner: self, settings: settings, locateSimctl: { simctl })
    }
}

/// A simctl that lists these devices, and gives each other command to `answer`.
func simctl(
    listing devices: String = Fixtures.list, _ answer: @escaping @Sendable (StubRunner.Call) async throws -> CommandResult = { _ in .ok }
) -> StubRunner {
    StubRunner { $0.command == .list ? .out(devices) : try await answer($0) }
}

extension [String] {
    static let list = ["list", "-j"]
}

/// Gives its values in turn, then the last one again and again.
final class Turns<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Value]
    init(_ values: [Value]) { self.values = values }
    func next() -> Value { lock.withLock { values.count > 1 ? values.removeFirst() : values[0] } }
}

extension CommandResult {
    static func out(_ text: String, exit: Int32 = 0) -> Self { Self(exitCode: exit, stdout: Data(text.utf8)) }
    static func err(_ text: String, exit: Int32 = 1) -> Self { Self(exitCode: exit, stderr: text) }
    static let ok = Self(exitCode: 0)
}

extension Simulator.Settings {
    /// Each limit another one, to tell them apart, and short: a test that waits in vain fails soon.
    static let short = Simulator.Settings(timeout: 4, longTimeout: 6)
}
