import Foundation
import Testing
@testable import AndroidWrapper

@Suite struct ProcessRunnerTests {
    private func sh(_ script: String, timeout: TimeInterval = 10) async throws -> CommandResult {
        try await ProcessRunner().run("/bin/sh", ["-c", script], timeout: timeout)
    }

    @Test func outputErrorsAndExitCodeComeBackApart() async throws {
        #expect(try await sh("echo out; echo err >&2; exit 3") == CommandResult(exitCode: 3, stdout: Data("out\n".utf8), stderr: "err\n"))
    }

    @Test func errorLinesArriveWhileTheCommandStillRuns() async throws {
        let lines = Received<String>()
        let task = Task {
            try await ProcessRunner().run("/bin/sh", ["-c", "printf 'one\\ntw' >&2; printf 'o ✓\\n' >&2; exec sleep 20"], timeout: 30) { lines.add($0) }
        }
        try await eventually("two lines arrive") { lines.values.count == 2 }
        #expect(lines.values == ["one", "two ✓"])
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func aLastErrorLineWithoutAnEndArrivesToo() async throws {
        let lines = Received<String>()
        let result = try await ProcessRunner().run("/bin/sh", ["-c", "printf 'one\\ntwo' >&2"], timeout: 10) { lines.add($0) }
        #expect(lines.values == ["one", "two"])
        #expect(result.stderr == "one\ntwo")
    }

    @Test func outputLargerThanAPipeDoesNotHang() async throws {
        let result = try await sh("head -c 1000000 /dev/zero; head -c 1000000 /dev/zero >&2")
        #expect(result.stdout.count == 1_000_000)
        #expect(result.stderr.utf8.count == 1_000_000)
    }

    @Test(arguments: [1, 0, -5, .nan, -.infinity] as [TimeInterval])
    func aSlowCommandIsStoppedAndNoLimitIsUnderOneSecond(timeout: TimeInterval) async {
        let start = ContinuousClock.now
        await #expect(throws: CommandError.timedOut) { try await sh("exec sleep 20", timeout: timeout) }
        #expect((.milliseconds(950)..<(.seconds(5))).contains(ContinuousClock.now - start))
    }

    @Test func anInfiniteTimeoutLetsTheCommandFinish() async throws {
        #expect(try await sh("echo done", timeout: .infinity).text == "done")
    }

    @Test func cancellingTheTaskStopsTheCommandAndTheProgramsItStarted() async throws {
        let started = Received<pid_t>()
        let task = Task {
            try await ProcessRunner().run("/bin/sh", ["-c", "sleep 30 </dev/null >/dev/null 2>&1 & echo $! >&2; wait"], timeout: 30) { line in
                if let process = pid_t(line) { started.add(process) }
            }
        }
        try await eventually("the command starts its program") { !started.values.isEmpty }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        try await eventually("the program ends") { kill(started.values[0], 0) != 0 }
    }

    @Test func aCancelledTaskStartsNothing() async {
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await ProcessRunner().run("/no/such/command", [], timeout: .infinity)
        }
        task.cancel()
        // It doesn't even find out that the command is missing.
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test(arguments: [30, .infinity] as [TimeInterval]) func aCancelledCommandDoesNotGiveItsHalfResult(timeout: TimeInterval) async throws {
        let started = Received<String>()
        let task = Task {
            try await ProcessRunner().run("/bin/sh", ["-c", "echo half; echo started >&2; exec sleep 20"], timeout: timeout) { started.add($0) }
        }
        try await eventually("the command starts") { !started.values.isEmpty }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func aMissingCommandIsNamedInTheError() async {
        let error = await #expect(throws: (any Error).self) { try await ProcessRunner().run("/no/such/command", [], timeout: 1) }
        #expect(error?.localizedDescription.contains("/no/such/command") == true)
    }
}
