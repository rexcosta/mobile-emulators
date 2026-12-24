import Foundation
import ImageIO
import Testing
@testable import SimulatorWrapper

private let device = Fixtures.booted
private let udid = Fixtures.booted.uuidString

@Suite struct ScreenTests {
    /// What needs a screen, and a file for it.
    enum Call: CaseIterable { case screenshot, gif, recording }

    private func make(
        _ call: Call, _ file: URL, of device: UUID = device, screen: Simulator.Screen = .outer, with runner: StubRunner
    ) async throws(Simulator.Error) {
        switch call {
        case .screenshot: try await runner.client().screenshot(of: device, screen: screen, to: file)
        case .gif: try await runner.client().screenshot(of: device, screen: screen, to: file, format: .gif)
        case .recording: _ = try await runner.client().startRecording(of: device, screen: screen, to: file)
        }
    }

    @Test(arguments: Call.allCases) func onlyABootedDeviceHasAScreen(call: Call) async throws {
        let folder = try TemporaryFolder()
        for (device, error) in [(1, .notBooted), (2, .notBooted), (6, .notBooted), (7, .notBooted), (9, .deviceNotFound)] as [(Int, Simulator.Error)] {
            let runner = simctl()
            await #expect(throws: error) { try await make(call, try folder.file("a"), of: Fixtures.device(device), with: runner) }
            #expect(runner.commands == [.list], "simctl would wait a minute for a picture, or record nothing")
        }
    }

    @Test(arguments: Call.allCases) func aFolderThatIsNotThereIsNamed(call: Call) async throws {
        let folder = try TemporaryFolder().url
        let runner = simctl()
        await #expect(throws: Simulator.Error.failed("There is no folder at \(folder.path)/none")) {
            try await make(call, folder.appending(path: "none/a"), with: runner)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test(arguments: Call.allCases) func onlyADuoHasAnInnerScreen(call: Call) async throws {
        let folder = try TemporaryFolder()
        let runner = simctl()
        await #expect(throws: Simulator.Error.failed("This simulator has no inner screen")) {
            try await make(call, try folder.file("a"), screen: .inner, with: runner)
        }
        #expect(runner.commands == [.list])
    }
}

@Suite struct ScreenshotTests {
    /// 2 by 3 pixels.
    private static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAIAAAA2iEnWAAAAEElEQVR42mP4zwAE/xlQKAA+1gX7ttb52gAAAABJRU5ErkJggg==")!
    /// Saves a picture where it is told to.
    private let camera = simctl(listing: Fixtures.listWithDuo) { call in
        try png.write(to: URL(filePath: call.command.last!))
        return .ok
    }

    @Test(arguments: [(.png, "png"), (.jpeg, "jpeg"), (.tiff, "tiff"), (.bmp, "bmp")] as [(Simulator.ImageFormat, String)])
    func simctlSavesItInThisFormat(format: Simulator.ImageFormat, name: String) async throws {
        let folder = try TemporaryFolder()
        let file = try folder.file("a 1")
        let runner = simctl()
        try await runner.client().screenshot(of: device, to: file, format: format)
        #expect(runner.calls.last == .init(arguments: ["io", udid, "screenshot", "--type=\(name)", file.path], timeout: 4))
    }

    /// simctl can't choose between its two screens.
    @Test(arguments: [(.outer, "1"), (.inner, "3")] as [(Simulator.Screen, String)], [.png, .gif] as [Simulator.ImageFormat])
    func aDuoGetsAPictureOfTheChosenScreen(screen: (name: Simulator.Screen, id: String), format: Simulator.ImageFormat) async throws {
        let folder = try TemporaryFolder()
        try await camera.client().screenshot(of: Fixtures.duo, screen: screen.name, to: try folder.file("a"), format: format)
        #expect(camera.commands.last?.dropLast() == ["io", Fixtures.duo.uuidString, "screenshot", "--display=\(screen.id)", "--type=png"])
    }

    /// simctl's help lists GIF, but it can't make one.
    @Test func aGIFIsMadeFromAPNG() async throws {
        let folder = try TemporaryFolder()
        let file = try folder.file("a", "the last one")
        try await camera.client().screenshot(of: device, to: file, format: .gif)
        #expect(try Data(contentsOf: file).starts(with: Data("GIF8".utf8)))
        let picture = try #require(CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        #expect(picture.width == 2 && picture.height == 3)

        let command = try #require(camera.commands.last)
        #expect(command[3] == "--type=png")
        #expect(!FileManager.default.fileExists(atPath: command[4]), "the PNG is gone")
    }

    @Test func aGIFThatCannotBeSavedIsAnError() async throws {
        let folder = try TemporaryFolder()
        await #expect(throws: Simulator.Error.failed("The GIF can't be saved as \(folder.url.path)")) {
            try await camera.client().screenshot(of: device, to: folder.url, format: .gif)
        }
    }

    @Test func aPictureThatSimctlCannotSaveIsAnErrorAlthoughItExitsWithZero() async throws {
        let folder = try TemporaryFolder()
        let words = "The file “shots” couldn’t be saved in the folder “pictures”."
        await #expect(throws: Simulator.Error.failed(words)) {
            try await simctl { _ in
                .err("An error was encountered processing the command (domain=NSCocoaErrorDomain, code=512):\n\(words)\n", exit: 0)
            }.client().screenshot(of: device, to: folder.url)
        }
    }
}

@Suite struct RecordingTests {
    private let folder: TemporaryFolder
    private let file: URL

    init() throws {
        folder = try TemporaryFolder()
        file = try folder.file("demo.mov")
    }

    /// A simctl that records a movie until its task is cancelled, and then gives `end`.
    private func recorder(movie: String = "movie", end: CommandResult = .ok, devices: String...) -> StubRunner {
        let lists = Turns(devices.isEmpty ? [Fixtures.list] : devices)
        return StubRunner { call, line in
            if call.command == .list { return .out(lists.next()) }
            try Data(movie.utf8).write(to: URL(filePath: call.command.last!))
            line("Note: No display specified. Defaulting to display: A632F1C8-FD9D-42E3-BC88-E8B08AABC0DE (screenID: 1, name: LCD)")
            line("Recording started")
            try? await Task.sleep(for: .seconds(20))
            return end
        }
    }

    @Test(arguments: [(.hevc, "hevc"), (.h264, "h264")] as [(Simulator.VideoCodec, String)])
    func itRunsUntilItIsStopped(codec: Simulator.VideoCodec, name: String) async throws {
        let runner = recorder()
        let recording = try await runner.client().startRecording(of: device, to: file, codec: codec)
        #expect(recording.file == file)
        let call = try #require(runner.calls.last)
        #expect(call.executable == "/bin/sh")
        #expect(call.arguments[2...] == ["\(getpid())", "/Xcode/simctl", "io", udid, "recordVideo", "--codec=\(name)", "--force", file.path])
        #expect(call.timeout == .infinity)
        #expect(call.stop == .interrupt(patience: 6))
        try await recording.stop()
        #expect(runner.commands.count == 2)
    }

    /// simctl can't choose between its two screens.
    @Test(arguments: [(.outer, "1"), (.inner, "3")] as [(Simulator.Screen, String)])
    func aDuoRecordsTheChosenScreen(screen: Simulator.Screen, id: String) async throws {
        let runner = recorder(devices: Fixtures.listWithDuo)
        try await runner.client().startRecording(of: Fixtures.duo, screen: screen, to: file, codec: .h264).stop()
        #expect(runner.commands.last == [
            "io", Fixtures.duo.uuidString, "recordVideo", "--display=\(id)", "--codec=h264", "--force", file.path,
        ])
    }

    @Test func manyTasksMayStopItAndALaterStopDoesNothing() async throws {
        let recording = try await recorder().client().startRecording(of: device, to: file)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<10 { group.addTask { try await recording.stop() } }
            try await group.waitForAll()
        }
        try FileManager.default.removeItem(at: file)
        try await recording.stop()
    }

    @Test func aCancelledTaskStopsItAndWaitsTooForACompleteMovie() async throws {
        let recording = try await recorder().client().startRecording(of: device, to: file)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await recording.stop()
        }
        try await task.value
    }

    @Test func aRecorderThatEndsAtOnceSaysWhy() async throws {
        let busy = """
            Error starting video recorder: Error Domain=NSPOSIXErrorDomain Code=16 "Resource busy" UserInfo={NSLocalizedFailureReason=A recording is already in progress}.
            An error was encountered processing the command (domain=NSPOSIXErrorDomain, code=16):
            The operation couldn’t be completed. A recording is already in progress

            """
        await #expect(throws: Simulator.Error.failed("The operation couldn’t be completed. A recording is already in progress")) {
            try await simctl { _ in .err(busy, exit: 16) }.client().startRecording(of: device, to: file)
        }
        await #expect(throws: Simulator.Error.failed("The recording ended early")) {
            try await simctl { _ in .err("Killed\n", exit: 9) }.client().startRecording(of: device, to: file)
        }
    }

    @Test func aRecorderThatNeverStartsIsStoppedWhenTheTimeIsUp() async throws {
        let ended = Received<Bool>()
        let runner = simctl { _ in
            try? await Task.sleep(for: .seconds(20))
            ended.add(Task.isCancelled)
            return .ok
        }
        await #expect(throws: Simulator.Error.timedOut) {
            try await runner.client(settings: Simulator.Settings(timeout: 1)).startRecording(of: device, to: file)
        }
        try await eventually("the recorder ends") { ended.values == [true] }
    }

    @Test func aDeviceThatWasShutDownMeanwhileIsNotBooted() async throws {
        let end = CommandResult.err(Fixtures.screenWentAway, exit: 1)
        let recording = try await recorder(end: end, devices: Fixtures.list, Fixtures.listAfterShutdown).client().startRecording(of: device, to: file)
        for _ in 0..<2 { await #expect(throws: Simulator.Error.notBooted, "each time") { try await recording.stop() } }
        #expect(FileManager.default.fileExists(atPath: file.path), "what was recorded until then stays")
    }

    @Test func aDeviceThatRestartedMeanwhileEndedTheRecordingEarly() async throws {
        let recording = try await recorder(end: .err(Fixtures.screenWentAway, exit: 1)).client().startRecording(of: device, to: file)
        await #expect(throws: Simulator.Error.failed("The recording ended early")) { try await recording.stop() }
    }

    @Test func aMovieWithNothingInItIsAnErrorAndIsDeleted() async throws {
        let recording = try await recorder(movie: "").client().startRecording(of: device, to: file)
        await #expect(throws: Simulator.Error.failed("The screen showed nothing to record")) { try await recording.stop() }
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
