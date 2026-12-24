import Foundation
import Testing
@testable import SimulatorWrapper

// With real processes: see StandInSimctl.

@Suite struct RecordingProcessTests {
    private let device = Fixtures.booted
    /// Each part would do something else in a shell.
    private let hostileName = "it's $(touch gone) \"`touch gone`\" ; touch gone & %20 #?* \\ \n é ✓ 🎉.mov"

    @Test func aStoppedRecordingIsCompleteAndLeavesNoProcessBehind() async throws {
        let simctl = try StandInSimctl()
        let file = simctl.folder.url.appending(path: hostileName)
        let recording = try await simctl.client().startRecording(of: device, to: file)
        try await recording.stop()
        #expect(try String(contentsOf: file, encoding: .utf8) == StandInSimctl.completeMovie)
        #expect(simctl.recorder == nil)
        #expect(!FileManager.default.fileExists(atPath: "gone"))
        // The loop next to it looks every 2 seconds.
        try await eventually("nothing is left") { try await simctl.processes().isEmpty }
    }

    @Test func aRecordingThatNobodyKeepsEndsAndItsMovieIsComplete() async throws {
        let simctl = try StandInSimctl()
        _ = try await simctl.client().startRecording(of: device, to: simctl.folder.url.appending(path: "a.mov"))
        try await eventually("the movie is complete") { try simctl.text("a.mov") == StandInSimctl.completeMovie }
    }

    /// The device takes one recording at a time: when the call ends, it is free for the next one.
    @Test func aStartThatIsCancelledEarlyLeavesNoRecorderBehind() async throws {
        let simctl = try StandInSimctl()
        let task = Task { try await simctl.client().startRecording(of: device, to: simctl.folder.url.appending(path: "a.mov")) }
        try await eventually("it starts") { simctl.recorder != nil }
        task.cancel()
        await #expect(throws: Simulator.Error.cancelled) { _ = try await task.value }
        #expect(simctl.recorder == nil)
        let movie = try simctl.text("a.mov")
        #expect(movie == StandInSimctl.completeMovie)
    }

    @Test func aRecordingEndsWhenTheAppIsGoneAndItsMovieIsComplete() async throws {
        let simctl = try StandInSimctl()
        // This program stands in for an app that quits while it records.
        let app = Process()
        app.executableURL = URL(filePath: "/bin/sleep")
        app.arguments = ["30"]
        try app.run()
        defer { app.terminate() }

        var client = simctl.client(appProcess: app.processIdentifier)
        client.runner = DeafRunner()
        let recording = try await client.startRecording(of: device, to: simctl.folder.url.appending(path: "a.mov"))
        try await Task.sleep(for: .seconds(2.5))
        #expect(try simctl.text("a.mov") == "start\n", "it goes on while the app is there")
        app.terminate()
        try await recording.stop()
        let movie = try simctl.text("a.mov")
        #expect(movie == StandInSimctl.completeMovie)
    }

    @Test func aScreenshotGetsItsFileNameUntouched() async throws {
        let simctl = try StandInSimctl()
        let file = simctl.folder.url.appending(path: hostileName)
        try await simctl.client().screenshot(of: device, to: file)
        #expect(try String(contentsOf: file, encoding: .utf8) == "picture\n")
    }
}

/// Reads the first message of a recorder and no more, like an app that is gone: the next one breaks the pipe.
private struct DeafRunner: CommandRunner {
    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, stop: StopSignal,
        onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        guard executable == "/bin/sh" else { return try await ProcessRunner().run(executable, arguments, timeout: timeout) }
        let recorder = Process(), messages = Pipe(), ended = Received<Int32>()
        recorder.executableURL = URL(filePath: executable)
        recorder.arguments = arguments
        recorder.standardOutput = messages
        recorder.standardError = messages
        recorder.terminationHandler = { ended.add($0.terminationStatus) }
        try recorder.run()
        onErrorLine(String(decoding: messages.fileHandleForReading.availableData, as: UTF8.self))
        try messages.fileHandleForReading.close()
        try await Task { try await eventually("the recorder ends") { !ended.values.isEmpty } }.value
        return CommandResult(exitCode: ended.values[0])
    }
}
