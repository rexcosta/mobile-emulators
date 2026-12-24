import Foundation
import Testing
@testable import SimulatorWrapper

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
            try await ProcessRunner().run("/bin/sh", ["-c", "printf 'one\\ntw' >&2; printf 'o ✓\\n' >&2; exec sleep 20"], timeout: 30, stop: .terminate) { lines.add($0) }
        }
        try await eventually("two lines arrive") { lines.values.count == 2 }
        #expect(lines.values == ["one", "two ✓"])
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func aLastErrorLineWithoutAnEndArrivesToo() async throws {
        let lines = Received<String>()
        let result = try await ProcessRunner().run("/bin/sh", ["-c", "printf 'one\\ntwo' >&2"], timeout: 10, stop: .terminate) { lines.add($0) }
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
            try await ProcessRunner().run("/bin/sh", ["-c", "sleep 30 </dev/null >/dev/null 2>&1 & echo $! >&2; wait"], timeout: 30, stop: .terminate) { line in
                if let process = pid_t(line) { started.add(process) }
            }
        }
        try await eventually("the command starts its program") { !started.values.isEmpty }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        try await eventually("the program ends") { kill(started.values[0], 0) != 0 }
    }

    /// Such as a service, in a session of its own: the signal doesn't reach it.
    @Test func aProgramThatGotAwayDoesNotHoldUpACancelledCommand() async throws {
        let started = Received<String>()
        let script = #"use POSIX; if (!fork) { setsid(); print STDERR "started\n"; sleep 4; exit } sleep 20"#
        let task = Task {
            try await ProcessRunner().run("/usr/bin/perl", ["-e", script], timeout: 30, stop: .terminate) { started.add($0) }
        }
        try await eventually("the program starts") { !started.values.isEmpty }
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(3))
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
            try await ProcessRunner().run("/bin/sh", ["-c", "echo half; echo started >&2; exec sleep 20"], timeout: timeout, stop: .terminate) { started.add($0) }
        }
        try await eventually("the command starts") { !started.values.isEmpty }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func aMissingCommandIsNamedInTheError() async {
        let error = await #expect(throws: (any Error).self) { try await ProcessRunner().run("/no/such/command", [], timeout: 1) }
        #expect(error?.localizedDescription.contains("/no/such/command") == true)
    }

    /// Runs a script until it says that it started, and then cancels its task, twice.
    private func interrupt(_ script: String, patience: TimeInterval = 10) async throws -> CommandResult {
        let lines = Received<String>()
        let task = Task {
            try await ProcessRunner().run("/bin/sh", ["-c", script], timeout: .infinity, stop: .interrupt(patience: patience)) { lines.add($0) }
        }
        try await eventually("the command starts") { !lines.values.isEmpty }
        task.cancel()
        task.cancel()
        return try await task.value
    }

    @Test(arguments: [10, .infinity] as [TimeInterval]) func anInterruptedCommandCompletesItsWorkAndGivesItsResult(patience: TimeInterval) async throws {
        let result = try await interrupt("trap 'echo complete; exit 7' INT; echo started >&2; while :; do sleep 0.05; done", patience: patience)
        #expect(result == CommandResult(exitCode: 7, stdout: Data("complete\n".utf8), stderr: "started\n"))
    }

    @Test func anInterruptedCommandGetsOneSignal() async throws {
        let script = "n=0; trap 'n=$((n+1))' INT; trap 'n=$((n+100))' TERM; echo started >&2; while [ $n = 0 ]; do sleep 0.05; done; sleep 0.5; echo $n"
        #expect(try await interrupt(script).text == "1")
    }

    @Test func anInterruptedCommandThatGoesOnIsKilledAfterItsPatience() async throws {
        let start = ContinuousClock.now
        await #expect(throws: CommandError.timedOut) { try await interrupt("trap '' INT; echo started >&2; exec sleep 20", patience: 1) }
        #expect((.milliseconds(950)..<(.seconds(5))).contains(ContinuousClock.now - start))
    }
}
