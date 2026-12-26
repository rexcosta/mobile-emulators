import Foundation
import Testing
@testable import AndroidWrapper

// With real processes: see StandInDevice.

@Suite struct EmulatorProcessTests {
    private let name = "Pixel_9_API_36"

    @Test func theEmulatorGoesOnAfterTheCallAndGetsItsArgumentsUntouched() async throws {
        let device = try StandInDevice()
        let emulators = device.client().emulators
        let hostile = ["-prop", "it's $(touch \(device.folder.url.path)/gone) \"`id`\"", "", "two\nlines", "*", "&"]
        let emulator = try await emulators.start(name, options: Android.StartOptions(showsWindow: false, extraArguments: hostile))
        #expect(emulator == .emulator)
        #expect(try device.text("arguments").split(separator: "\0", omittingEmptySubsequences: false).dropLast().map(String.init) == ["-avd", name, "-no-window"] + hostile)
        #expect(!device.has("gone"))

        let process = try #require(device.emulatorProcess)
        try await Task.sleep(for: .milliseconds(200))
        #expect(kill(process, 0) == 0)
        #expect(try await emulators.list().map(\.emulator) == [.emulator, nil])

        try await emulators.shutDown(emulator)
        #expect(try await emulators.list().map(\.emulator) == [nil, nil])
        try await eventually("the emulator ends") { kill(process, 0) != 0 }
    }

    @Test func aCancelledStartLeavesTheEmulatorRunningAndTheNextOneFindsIt() async throws {
        let device = try StandInDevice()
        try FileManager.default.removeItem(at: device.folder.url.appending(path: "booted"))
        let emulators = device.client().emulators
        let task = Task { try await emulators.start(name) }
        try await eventually("the emulator runs") { device.emulatorProcess != nil }
        let process = device.emulatorProcess
        task.cancel()
        await #expect(throws: Android.Error.cancelled) { try await task.value }

        try await Task.sleep(for: .milliseconds(200))
        _ = try device.folder.file("booted", "1\n")
        #expect(try await emulators.start(name) == .emulator)
        #expect(device.emulatorProcess == process)
    }

    /// The next emulator gets the port of the one before, and so its serial.
    @Test func aDeviceThatAnAppKeepsDoesNotReachTheNextEmulator() async throws {
        let device = try StandInDevice()
        let android = device.client()
        let kept = try await android.emulators.start(name)
        try await android.emulators.shutDown(kept)
        let next = try await android.emulators.start("Medium_Phone")
        #expect(next.serial == kept.serial)

        await #expect(throws: Android.Error.notFound) { try await android.files.delete(device.temporary.path, on: kept) }
        await #expect(throws: Android.Error.notFound) { try await android.emulators.shutDown(kept) }
        #expect(device.has("tmp"))
        #expect(try await android.emulators.list().map(\.emulator) == [nil, next], "it still runs")
        try await android.emulators.shutDown(next)
    }

    /// On a busy Mac, it can be silent for longer than a call waits. What it is told meanwhile, it does later.
    @Test(arguments: ["offline", "device"]) func theNextEmulatorIsNotClosedWhileItStartsAndIsSilent(state: String) async throws {
        let device = try StandInDevice()
        _ = try await device.client().emulators.start("Medium_Phone")
        let process = try #require(device.emulatorProcess)
        _ = try device.folder.file("state", state)
        let silent = try device.folder.file("silent", "")

        let emulators = device.client(settings: Android.Settings(timeout: 3, longTimeout: 5)).emulators
        await #expect(throws: state == "offline" ? Android.Error.notReady(.offline) : .timedOut) { try await emulators.shutDown(.emulator) }
        try FileManager.default.removeItem(at: silent)
        try await Task.sleep(for: .milliseconds(500))
        #expect(kill(process, 0) == 0, "it goes on with its start")
    }

    @Test func anEmulatorThatStopsAtOnceSaysWhy() async throws {
        let device = try StandInDevice()
        await #expect(throws: Android.Error.failed("No space left")) {
            try await device.client().emulators.start(name, options: Android.StartOptions(extraArguments: ["-fail"]))
        }
    }
}

/// Names of files. Each would do something else in a shell, or break the list of a folder.
let hostileNames = [
    "plain.txt", "a b  c", "it's", "\"double\"", "$(touch gone)", "`touch gone`", "$HOME", "a;touch gone", "a&b|c", "*", "?[a]", "-rf", "~", "#",
    "back\\slash", "new\nline", " space at the ends ", "81a4 1 2 fake", "é ✓ 🎉", "'\u{301}accent",
]

@Suite struct FileProcessTests {
    @Test func aNameWithAnyCharacterGoesThroughEveryCall() async throws {
        let device = try StandInDevice()
        try await device.startEmulator()
        let files = device.client().files
        let top = device.temporary.path + "/it's a folder $(touch gone)"
        try await files.makeFolder(top, on: .emulator)
        #expect(try await files.list(top, on: .emulator) == [])
        for name in hostileNames {
            let here = try device.folder.file("source", "hello \(name)")
            try await files.push(here, to: "\(top)/\(name)", on: .emulator)
        }

        let entries = try await files.list(top, on: .emulator)
        #expect(entries.map { Array($0.name.utf8) } == hostileNames.sorted().map { Array($0.utf8) })
        #expect(entries.allSatisfy { $0.kind == .file && $0.size > 6 && abs($0.modified.timeIntervalSinceNow) < 60 })

        for entry in entries {
            #expect(try await files.read(entry.path, on: .emulator) == Data("hello \(entry.name)".utf8))
            let copy = device.folder.url.appending(path: "copy")
            try await files.pull(entry.path, from: .emulator, to: copy)
            #expect(try Data(contentsOf: copy) == Data("hello \(entry.name)".utf8))
            try await files.delete(entry.path, on: .emulator)
        }
        #expect(try await files.list(top, on: .emulator) == [])
        try await files.delete(top, on: .emulator)
        await #expect(throws: Android.Error.notFound) { try await files.list(top, on: .emulator) }
        await #expect(throws: Android.Error.notFound) { try await files.delete(top, on: .emulator) }
        await #expect(throws: Android.Error.notFound) { try await files.read(top, on: .emulator) }
        #expect(!FileManager.default.fileExists(atPath: "gone"))
    }

    @Test func aLinkToAFolderIsListedAndDeletingItKeepsTheFolder() async throws {
        let device = try StandInDevice()
        try await device.startEmulator()
        let files = device.client().files
        let folder = device.temporary.path
        try await files.makeFolder("\(folder)/real/inside", on: .emulator)
        try FileManager.default.createSymbolicLink(atPath: "\(folder)/link", withDestinationPath: "\(folder)/real")
        #expect(try await files.list(folder, on: .emulator).map(\.kind) == [.link, .folder])
        #expect(try await files.list("\(folder)/link", on: .emulator).map(\.path) == ["\(folder)/link/inside"])
        try await files.delete("\(folder)/link/", on: .emulator)
        #expect(try await files.list(folder, on: .emulator).map(\.name) == ["real"])
        #expect(try await files.list("\(folder)/real", on: .emulator).map(\.name) == ["inside"])
    }
}

@Suite struct RecordingProcessTests {
    @Test func aStoppedRecordingIsCompleteAndLeavesNothingOnTheDevice() async throws {
        let device = try StandInDevice()
        try await device.startEmulator()
        let file = device.folder.url.appending(path: "it's a demo.mp4")
        let recording = try await device.client().screen.startRecording(of: .emulator, to: file)
        // On a busy Mac, the stand-in can need longer to begin than the client looks for a video here.
        try await eventually("it records") { try FileManager.default.contentsOfDirectory(atPath: device.temporary.path).count == 1 }
        try await recording.stop()
        #expect(try String(contentsOf: file, encoding: .utf8) == "start\nend\n")
        #expect(try FileManager.default.contentsOfDirectory(atPath: device.temporary.path) == [])
    }

    @Test func aRecordingThatNobodyKeepsEnds() async throws {
        let device = try StandInDevice()
        try await device.startEmulator()
        _ = try await device.client().screen.startRecording(of: .emulator, to: device.folder.url.appending(path: "demo.mp4"))
        try await eventually("the video is deleted") { try FileManager.default.contentsOfDirectory(atPath: device.temporary.path).isEmpty }
    }

    /// This program stands in for an app that ends while it records.
    private func startApp() throws -> Process {
        let app = Process()
        app.executableURL = URL(filePath: "/bin/sleep")
        app.arguments = ["30"]
        try app.run()
        return app
    }

    @Test func theVideoOfAnAppThatWasKilledIsDeletedByTheNextRecording() async throws {
        let device = try StandInDevice()
        try await device.startEmulator()
        func videos() throws -> Set<String> { Set(try FileManager.default.contentsOfDirectory(atPath: device.temporary.path)) }
        func startRecording(app: pid_t) async throws -> (recording: any Android.Recording, video: String) {
            let before = try videos()
            let recording = try await device.client(appProcess: app).screen.startRecording(of: .emulator, to: device.folder.url.appending(path: "demo.mp4"))
            try await eventually("it records") { try !videos().subtracting(before).isEmpty }
            return (recording, try #require(try videos().subtracting(before).first))
        }

        let killed = try startApp(), other = try startApp()
        defer { killed.terminate(); other.terminate() }
        let left = try await startRecording(app: killed.processIdentifier)
        let running = try await startRecording(app: other.processIdentifier)
        kill(killed.processIdentifier, SIGKILL)
        killed.waitUntilExit()

        let next = try await startRecording(app: getpid())
        #expect(try videos() == [running.video, next.video])
        try await next.recording.stop()
        try await running.recording.stop()
        #expect(try videos() == [])
        // An app that is killed never lets go of its recording.
        withExtendedLifetime(left) {}
    }

    @Test func aRecordingEndsWhenTheAppIsGone() async throws {
        let device = try StandInDevice()
        try await device.startEmulator()
        let app = try startApp()
        defer { app.terminate() }

        let ended = Received<Bool>()
        let adb = device.client(appProcess: app.processIdentifier).adb
        let recorder = Task {
            _ = try? await adb.runForThisApp(["shell", "exec screenrecord /data/local/tmp/a.mp4"], on: .emulator) { _ in }
            ended.add(true)
        }
        defer { recorder.cancel() }
        try await eventually("it records") { device.has("tmp/a.mp4") }
        try await Task.sleep(for: .seconds(2.5))
        #expect(ended.values.isEmpty, "it goes on while the app is there")
        app.terminate()
        try await eventually("adb ends") { !ended.values.isEmpty }
    }
}
