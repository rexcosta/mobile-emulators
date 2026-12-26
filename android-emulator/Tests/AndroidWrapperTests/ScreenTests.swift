import Foundation
import Testing
@testable import AndroidWrapper

@Suite struct ScreenshotTests {
    private static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0xFF, 0x0D, 0x0A])

    @Test func theBytesArriveUntouched() async throws {
        // Android's warnings, such as one about a second display, go to stderr and stay out of the picture.
        let runner = StubRunner(CommandResult(exitCode: 0, stdout: Self.png, stderr: "[Warning] Multiple displays were found\n"))
        #expect(try await runner.client().screen.screenshot(of: .phone) == Self.png)
        #expect(runner.commands == [["shell", "screencap -p"]])
    }

    @Test func anAnswerThatIsNotAPictureIsAnError() async {
        await #expect(throws: Android.Error.failed("The device sent no picture")) { try await StubRunner(.ok).client().screen.screenshot(of: .phone) }
        await #expect(throws: Android.Error.failed("screencap: Capturing failed.")) {
            try await StubRunner(.err("screencap: Capturing failed.\n")).client().screen.screenshot(of: .phone)
        }
    }
}

@Suite struct RecordingTests {
    /// A device that records until it is told to stop.
    private final class Recorder: Sendable {
        let gate = Gate()
        let ended = Received<Bool>()
        /// What is in /data/local/tmp already.
        let files: [String]
        let apiLevel: String
        let started: Turns<CommandResult>
        let pulls: Turns<CommandResult>

        /// `started` answers whether the video has begun, and `pulls` whether it was copied.
        init(files: [String] = [], apiLevel: String = "36", started: [CommandResult] = [.out("recording\n")], pulls: [CommandResult] = [.ok]) {
            self.files = files
            self.apiLevel = apiLevel
            self.started = Turns(started)
            self.pulls = Turns(pulls)
        }

        func runner() -> StubRunner {
            StubRunner { [self] call, onErrorLine in
                let shell = call.shell ?? ""
                if shell.contains("getprop") { return .out("\(apiLevel)\n") }
                if shell == "ls /data/local/tmp" { return .out(files.map { "\($0)\n" }.joined()) }
                if shell.contains("screenrecord") {
                    onErrorLine("4321")
                    defer { ended.add(true) }
                    try await gate.wait()
                    return .err("4321\n", exit: 0)
                }
                if shell.contains("echo recording") { return started.next() }
                if shell.hasPrefix("kill -INT") { gate.open() }
                if call.command.first == "pull" {
                    let answer = pulls.next()
                    if answer.exitCode == 0 { try Data("video".utf8).write(to: URL(filePath: call.command[2])) }
                    return answer
                }
                return .ok
            }
        }
    }

    private let folder = try! TemporaryFolder()
    private var file: URL { folder.url.appending(path: "demo.mp4") }

    @Test func itRecordsUntilStopThenCopiesTheVideoAndDeletesIt() async throws {
        let runner = Recorder(started: [.ok, .ok, .out("recording\n")]).runner()
        let recording = try await runner.client().screen.startRecording(of: .emulator, to: file)
        #expect(runner.shellLines.filter { $0.contains("echo recording") }.count == 3, "it returns when the video has begun")
        #expect(recording.device == .emulator)
        #expect(recording.file == file)
        let line = try #require(runner.shellLines.first { $0.contains("screenrecord") })
        let video = try #require(line.split(separator: " ").last.map(String.init))
        #expect(video.hasPrefix("/data/local/tmp/") && video.hasSuffix(".mp4"))
        #expect(line == "echo $$ >&2; exec screenrecord --time-limit 0 \(video)")
        #expect(runner.calls.first { $0.shell == line }?.timeout == .infinity)

        try await recording.stop()
        #expect(try Data(contentsOf: file) == Data("video".utf8))
        #expect(runner.commands.suffix(3) == [["shell", "kill -INT 4321"], ["pull", video, file.path], ["shell", "rm -f \(video)"]])

        let count = runner.calls.count
        try await recording.stop()
        #expect(runner.calls.count == count, "a second stop does nothing")
    }

    @Test(arguments: [
        ("36", Android.RecordingOptions(timeLimit: 12.2, bitRate: 8_000_000), "--time-limit 13 --bit-rate 8000000 "), ("36", .init(timeLimit: 600), "--time-limit 600 "),
        ("36", .init(timeLimit: 0), "--time-limit 1 "), ("36", .init(timeLimit: .infinity), "--time-limit 0 "),
        // Before Android 14, 3 minutes is the longest, and 0 is refused.
        ("33", .defaults, "--time-limit 180 "), ("33", .init(timeLimit: 600), "--time-limit 180 "), ("24", .init(timeLimit: 20), "--time-limit 20 "),
    ])
    func theOptionsBecomeArguments(apiLevel: String, options: Android.RecordingOptions, arguments: String) async throws {
        let runner = Recorder(apiLevel: apiLevel).runner()
        let recording = try await runner.client().screen.startRecording(of: .emulator, to: file, options: options)
        let line = try #require(runner.shellLines.first { $0.contains("screenrecord") })
        #expect(line.hasPrefix("echo $$ >&2; exec screenrecord \(arguments)/data/local/tmp/"))
        try await recording.stop()
    }

    @Test func aRecordingThatEndedByItselfIsCopiedAllTheSame() async throws {
        let recorder = Recorder()
        let runner = recorder.runner()
        let recording = try await runner.client().screen.startRecording(of: .emulator, to: file, options: .init(timeLimit: 1))
        recorder.gate.open()
        try await eventually("the recorder ends") { !recorder.ended.values.isEmpty }
        try await Task.sleep(for: .milliseconds(20))
        try await recording.stop()
        #expect(FileManager.default.fileExists(atPath: file.path))
        // Its process ID may belong to another process by now.
        #expect(!runner.shellLines.contains { $0.hasPrefix("kill") })
    }

    @Test func aStopThatCouldNotCopyCanBeRepeated() async throws {
        let runner = Recorder(pulls: [.err("adb: error: cannot create file: No space left on device\n"), .ok]).runner()
        let recording = try await runner.client().screen.startRecording(of: .emulator, to: file)
        await #expect(throws: Android.Error.failed("cannot create file: No space left on device")) { try await recording.stop() }
        try await recording.stop()
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(runner.shellLines.filter { $0.hasPrefix("kill") }.count == 1)
        #expect(runner.shellLines.filter { $0.hasPrefix("rm") }.count == 1)
    }

    @Test func aRecorderThatNeedsLongToFinishIsNotToldTwice() async throws {
        let finish = Gate()
        let runner = StubRunner { call, onErrorLine in
            let shell = call.shell ?? ""
            if shell.contains("getprop") { return .out("36\n") }
            if shell.contains("echo recording") { return .out("recording\n") }
            if call.command.first == "pull" { try Data("video".utf8).write(to: URL(filePath: call.command[2])) }
            guard shell.contains("screenrecord") else { return .ok }
            onErrorLine("4321")
            try await finish.wait()
            return .err("4321\n", exit: 0)
        }
        let recording = try await runner.client(settings: Android.Settings(timeout: 1)).screen.startRecording(of: .emulator, to: file)
        await #expect(throws: Android.Error.timedOut) { try await recording.stop() }
        await #expect(throws: Android.Error.timedOut, "it still finishes") { try await recording.stop() }
        finish.open()
        try await recording.stop()
        // A second signal would end the recorder before its video is complete.
        #expect(runner.shellLines.filter { $0.hasPrefix("kill") }.count == 1)
    }

    @Test func aStopCanBeCancelled() async throws {
        // The recorder never ends.
        let recorder = Recorder()
        let runner = StubRunner { call, onErrorLine in
            if (call.shell ?? "").hasPrefix("kill -INT") { return .ok }
            return try await recorder.runner().run(call.executable, call.arguments, timeout: call.timeout, onErrorLine: onErrorLine)
        }
        let recording = try await runner.client().screen.startRecording(of: .emulator, to: file)
        let task = Task { try await recording.stop() }
        try await eventually("it asks the recorder to stop") { runner.shellLines.contains { $0.hasPrefix("kill -INT") } }
        task.cancel()
        await #expect(throws: Android.Error.cancelled) { try await task.value }
    }

    @Test func aVideoThatStaysOnTheDeviceIsNoFailure() async throws {
        // The device goes away right after the copy.
        let recorder = Recorder()
        let runner = StubRunner { call, onErrorLine in
            if (call.shell ?? "").hasPrefix("rm") { return .err("error: device 'emulator-5554' not found\n") }
            return try await recorder.runner().run(call.executable, call.arguments, timeout: call.timeout, onErrorLine: onErrorLine)
        }
        let recording = try await runner.client().screen.startRecording(of: .emulator, to: file)
        try await recording.stop()
        #expect(try Data(contentsOf: file) == Data("video".utf8))
    }

    @Test func twoStopsAtOnceCopyOnce() async throws {
        let runner = Recorder().runner()
        let recording = try await runner.client().screen.startRecording(of: .emulator, to: file)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<5 { group.addTask { try await recording.stop() } }
            try await group.waitForAll()
        }
        #expect(runner.commands.filter { $0.first == "pull" }.count == 1)
        #expect(runner.shellLines.filter { $0.hasPrefix("kill") }.count == 1)
    }

    @Test func aRecorderThatStopsAtOnceSaysWhy() async {
        let runner = StubRunner { call, onErrorLine in
            let shell = call.shell ?? ""
            if shell.contains("getprop") { return .out("36\n") }
            guard shell.contains("screenrecord") else { return .err("kill: 4321: No such process\n") }
            onErrorLine("4321")
            return .err("4321\nBit rate 5bps outside acceptable range [100000,200000000]\n", exit: 2)
        }
        await #expect(throws: Android.Error.failed("Bit rate 5bps outside acceptable range [100000,200000000]")) {
            try await runner.client().screen.startRecording(of: .emulator, to: file, options: .init(bitRate: 5))
        }
    }

    @Test func aVideoThatNeverBeganIsAnError() async throws {
        // The screen is off: the recorder runs, and its file stays empty.
        let recorder = Recorder(started: [.ok])
        let runner = StubRunner { call, onErrorLine in
            guard call.command.first == "pull" else { return try await recorder.runner().run(call.executable, call.arguments, timeout: 1, onErrorLine: onErrorLine) }
            try Data().write(to: URL(filePath: call.command[2]))
            return .ok
        }
        let recording = try await runner.client().screen.startRecording(of: .emulator, to: file)
        #expect(runner.shellLines.filter { $0.contains("echo recording") }.count == 10, "it waits for the first picture only a little")
        await #expect(throws: Android.Error.failed("The screen showed nothing to record")) { try await recording.stop() }
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    /// A device that takes the command and never answers.
    private func silentRunner() -> StubRunner {
        StubRunner { call in
            if (call.shell ?? "").contains("getprop") { return .out("36\n") }
            if (call.shell ?? "").contains("screenrecord") { try await Task.sleep(for: .seconds(20)) }
            return .ok
        }
    }

    @Test func aDeviceThatDoesNotAnswerIsNotWaitedForWithoutEnd() async throws {
        let start = ContinuousClock.now
        await #expect(throws: Android.Error.timedOut) {
            try await silentRunner().client(settings: Android.Settings(timeout: 1)).screen.startRecording(of: .emulator, to: file)
        }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func aStartThatWaitsForTheDeviceCanBeCancelled() async throws {
        let start = ContinuousClock.now
        let runner = silentRunner()
        let task = Task { try await runner.client().screen.startRecording(of: .emulator, to: file) }
        try await eventually("it waits for the recorder") { runner.shellLines.contains { $0.contains("screenrecord") } }
        task.cancel()
        await #expect(throws: Android.Error.cancelled) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func aFolderThatIsMissingOnThisMacIsSaidBeforeRecording() async {
        let runner = Recorder().runner()
        await #expect(throws: Android.Error.failed("There is no folder at \(folder.url.path)/gone")) {
            try await runner.client().screen.startRecording(of: .emulator, to: folder.url.appending(path: "gone/demo.mp4"))
        }
        #expect(!runner.shellLines.contains { $0.contains("screenrecord") })
    }

    @Test func aRecordingThatNobodyKeepsEndsAndLeavesNoVideo() async throws {
        let recorder = Recorder()
        let runner = recorder.runner()
        _ = try await runner.client().screen.startRecording(of: .emulator, to: file)
        try await eventually("the video is deleted") { runner.shellLines.last?.hasPrefix("rm -f /data/local/tmp/") == true }
        #expect(recorder.ended.values == [true])
    }

    /// Starts a recording as the app with this process, stops it, and gives the name of its video on the device.
    private func video(ofApp process: pid_t) async throws -> String {
        let runner = Recorder().runner()
        var client = runner.client()
        client.adb.appProcess = process
        try await client.screen.startRecording(of: .emulator, to: file).stop()
        let line = try #require(runner.shellLines.first { $0.contains("screenrecord") })
        return try #require(line.split(separator: "/").last.map(String.init))
    }

    /// No `deinit` runs when an app is killed, so its video stays on the device.
    @Test func theVideosOfAppsThatEndedAreDeletedBeforeTheNextRecording() async throws {
        let ended = try await [video(ofApp: 4242), video(ofApp: 4242), video(ofApp: 4343)]
        // One of an app that still runs may be one that records, or one that is recorded and not saved yet.
        let running = try await [video(ofApp: 4444), video(ofApp: getpid())]
        // As the same app on another Mac would name it: its processes can't be looked for on this one.
        let parts = ended[0].split(separator: "-", omittingEmptySubsequences: false)
        let elsewhere = ([parts[0], "00000000"] + parts[2...]).joined(separator: "-")
        let others = ["AndroidWrapper-36C8E660-ECF3-425E-8839-777328528FB9.mp4", "AndroidWrapper-notes.txt", "AndroidWrapper", "demo.mp4", "4242"]

        let runner = Recorder(files: ended + running + [elsewhere] + others).runner()
        let recording = try await runner.client(isRunning: { ![4242, 4343].contains($0) }).screen.startRecording(of: .emulator, to: file)
        let deletions = runner.shellLines.filter { $0.hasPrefix("rm") }
        #expect(deletions == ["rm -f " + ended.map { "/data/local/tmp/\($0)" }.joined(separator: " ")])
        let lines = runner.shellLines
        #expect(try #require(lines.firstIndex { $0.hasPrefix("rm") }) < #require(lines.firstIndex { $0.contains("screenrecord") }), "it makes room first")
        try await recording.stop()
    }

    @Test func aDeviceWithoutLeftVideosIsNotAskedToDeleteAny() async throws {
        let runner = Recorder(files: ["demo.mp4"]).runner()
        let recording = try await runner.client(isRunning: { _ in false }).screen.startRecording(of: .emulator, to: file)
        #expect(!runner.shellLines.contains { $0.hasPrefix("rm") })
        try await recording.stop()
    }

    /// Anyone can make a file there. What the device's shell gets must stay one name.
    @Test func aNameThatIsNoVideoOfThisPackageIsNeverRunByTheDevicesShell() async throws {
        let video = try await video(ofApp: 4242)
        let hostile = ["", "$(reboot)", " x", ";reboot"].map { video.replacingOccurrences(of: ".mp4", with: "\($0).mp4") }
        let runner = Recorder(files: hostile).runner()
        let recording = try await runner.client(isRunning: { _ in false }).screen.startRecording(of: .emulator, to: file)
        #expect(runner.shellLines.filter { $0.hasPrefix("rm") } == ["rm -f /data/local/tmp/\(video)"])
        try await recording.stop()
    }

    @Test(arguments: ["ls ", "rm "]) func leftVideosThatCannotBeDeletedDoNotStopARecording(command: String) async throws {
        let recorder = Recorder(files: [try await video(ofApp: 4242)])
        let runner = StubRunner { call, onErrorLine in
            if (call.shell ?? "").hasPrefix(command) { return .err("\(command): Permission denied\n") }
            return try await recorder.runner().run(call.executable, call.arguments, timeout: call.timeout, onErrorLine: onErrorLine)
        }
        let recording = try await runner.client(isRunning: { _ in false }).screen.startRecording(of: .emulator, to: file)
        #expect(runner.shellLines.contains { $0.hasPrefix(command) })
        try await recording.stop()
        #expect(try Data(contentsOf: file) == Data("video".utf8))
    }

    @Test func aStartThatIsCancelledWhileItDeletesLeftVideosRecordsNothing() async throws {
        let runner = StubRunner { call in
            if (call.shell ?? "").hasPrefix("ls ") { throw CancellationError() }
            return .out("36\n")
        }
        await #expect(throws: Android.Error.cancelled) { try await runner.client().screen.startRecording(of: .emulator, to: file) }
        #expect(!runner.shellLines.contains { $0.contains("screenrecord") })
    }

    @Test func aCancelledStartLeavesNoRecordingBehind() async throws {
        let recorder = Recorder()
        let runner = StubRunner { call, onErrorLine in
            if (call.shell ?? "").contains("echo recording") { try await Task.sleep(for: .seconds(20)) }
            return try await recorder.runner().run(call.executable, call.arguments, timeout: call.timeout, onErrorLine: onErrorLine)
        }
        let task = Task { try await runner.client().screen.startRecording(of: .emulator, to: file) }
        try await eventually("it waits for the first picture") { runner.shellLines.contains { $0.contains("echo recording") } }
        task.cancel()
        await #expect(throws: Android.Error.cancelled) { try await task.value }
        try await eventually("the video is deleted") { runner.shellLines.last?.hasPrefix("rm -f /data/local/tmp/") == true }
        #expect(recorder.ended.values == [true])
    }
}
