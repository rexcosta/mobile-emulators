import Foundation
import Subprocess
import System

// Taken from gh-wrapper's CommandRunning, with a choice of stop signal. Internal here: an app that uses both packages
// sees only one of them.

struct CommandResult: Sendable, Equatable {
    var exitCode: Int32
    var stdout = Data()
    var stderr = ""

    /// What it printed, without the space around it.
    var text: String { String(decoding: stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum CommandError: Error, Equatable {
    case timedOut
}

/// How a command is stopped when its task is cancelled or its time is up.
enum StopSignal: Sendable, Equatable {
    /// SIGTERM, and SIGKILL if it still runs 2 seconds later. The call throws.
    case terminate
    /// One SIGINT, as Ctrl-C sends it, for a command that completes its work then. The call gives its result, also when
    /// the task was cancelled. If it still runs after this many seconds, it gets SIGKILL, and the call throws `timedOut`.
    case interrupt(patience: TimeInterval)
}

/// Starts a command and waits for it: a process in the app, a stub in tests.
protocol CommandRunner: Sendable {
    /// `onErrorLine` gets each line of standard error as soon as the command prints it.
    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, stop: StopSignal,
        onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult
}

extension CommandRunner {
    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await run(executable, arguments, timeout: timeout, stop: .terminate, onErrorLine: { _ in })
    }
}

extension TimeInterval {
    /// About 30 years: longer time limits never end.
    static let longestTimeLimit: TimeInterval = 1e9

    /// A time limit of at least 1 second. A shorter one, 0, a negative one or NaN becomes 1 second: it would end a
    /// command at once, never end it, or crash. `.infinity` stays: no limit.
    var asTimeLimit: TimeInterval { self >= 1 ? self : 1 }
}

/// Runs `body`. When the time is up, cancels it and throws `CommandError.timedOut`.
func withTimeLimit<T: Sendable>(_ limit: TimeInterval, _ body: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T?.self) { group in
        group.addTask { try await body() }
        // `Task.sleep` crashes on a time too long to count, such as `.infinity`: that one never ends.
        if limit < .longestTimeLimit {
            group.addTask {
                try await Task.sleep(for: .seconds(limit))
                return nil  // The time is up.
            }
        }
        // The first to finish wins, and the other is cancelled.
        defer { group.cancelAll() }

        guard let result = try await group.next() ?? nil else { throw CommandError.timedOut }
        return result
    }
}

/// Runs a command with swift-subprocess. A time limit under 1 second, or NaN, is 1 second, and `.infinity` means no
/// limit.
///
/// Each command starts in a session of its own, without the app's terminal: a command that is cancelled or times out is
/// stopped with the programs it started.
struct ProcessRunner: CommandRunner {
    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, stop: StopSignal,
        onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        try await withTimeLimit(timeout.asTimeLimit) { try await launch(executable, arguments, stop: stop, onErrorLine: onErrorLine) }
    }

    private func launch(
        _ executable: String, _ arguments: [String], stop: StopSignal, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        // A task cancelled before the command starts runs nothing.
        try Task.checkCancellation()

        var options = PlatformOptions()
        options.createSession = true
        options.teardownSequence = switch stop {
        // In a session of its own, the command leads its own process group, so the programs it started get it too.
        case .terminate: [.gracefulShutDown(toProcessGroup: true, allowedDurationToNextStep: .seconds(2))]
        case .interrupt(let patience):
            [.send(signal: .interrupt, allowedDurationToNextStep: .seconds(min(patience.asTimeLimit, .longestTimeLimit)))]
        }

        do {
            let result = try await Subprocess.run(
                .path(FilePath(executable)), arguments: Arguments(arguments), environment: .inherit,
                platformOptions: options, input: .none, output: .sequence, error: .sequence
            ) { execution in
                // Read in a task of its own, which isn't cancelled with this one: a cancelled read closes the pipes, and a
                // command that completes its work after its signal would be killed by the next thing it prints.
                try await Task {
                    // Both pipes are read at once: a full pipe nobody reads would block the process.
                    async let errors = execution.standardError.collect(onLine: onErrorLine)
                    let output = try await execution.standardOutput.collect()
                    return try await (output, errors)
                }.value
            }
            // What a stopped command printed still comes back: half a result, unless it could complete its work.
            if Task.isCancelled {
                if stop == .terminate { throw CancellationError() }
                if case .signaled(SIGKILL) = result.terminationStatus { throw CommandError.timedOut }
            }

            let (output, errors) = result.closureResult
            return CommandResult(
                exitCode: result.terminationStatus.code, stdout: output, stderr: String(decoding: errors, as: UTF8.self)
            )
        } catch let error as SubprocessError {
            throw SubprocessFailure(error: error)
        }
    }
}

/// Says in words what went wrong: for a `SubprocessError`, Foundation shows only its type and a number.
private struct SubprocessFailure: LocalizedError {
    var error: SubprocessError
    var errorDescription: String? { error.description }
}

extension TerminationStatus {
    /// The exit code or, for a command stopped by a signal, the signal: what Foundation's `Process` gave.
    fileprivate var code: Int32 {
        switch self {
        case .exited(let code), .signaled(let code): code
        }
    }
}

extension SubprocessOutputSequence {
    /// Reads until the other side closes.
    fileprivate func collect() async throws -> Data {
        var data = Data()
        for try await buffer in self {
            buffer.withUnsafeBytes { data.append(contentsOf: $0) }
        }
        return data
    }

    /// Reads until the other side closes, handing over each line once it is complete.
    fileprivate func collect(onLine: (String) -> Void) async throws -> Data {
        var data = Data()
        var lineStart = data.startIndex

        for try await buffer in self {
            var searchStart = data.endIndex
            buffer.withUnsafeBytes { data.append(contentsOf: $0) }
            while let lineEnd = data[searchStart...].firstIndex(of: UInt8(ascii: "\n")) {
                onLine(String(decoding: data[lineStart..<lineEnd], as: UTF8.self))
                lineStart = lineEnd + 1
                searchStart = lineStart
            }
        }
        if lineStart < data.endIndex {
            onLine(String(decoding: data[lineStart...], as: UTF8.self))
        }

        return data
    }
}
