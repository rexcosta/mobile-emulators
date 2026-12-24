import AndroidWrapper
import Foundation
import Testing

/// Against a real emulator, and only when ANDROID_WRAPPER_LIVE_AVD names an AVD. Each test starts it when it isn't
/// running, and cleans up what it made on it. The last one stops it.
private let avd = ProcessInfo.processInfo.environment["ANDROID_WRAPPER_LIVE_AVD"] ?? ""

@Suite(.serialized, .enabled(if: !avd.isEmpty)) struct LiveTests {
    private let android = Android.client()
    private func emulator() async throws -> Android.Device { try await android.emulators.start(avd) }

    @Test func aStartedAVDIsListedWithItsEmulator() async throws {
        let emulator = try await emulator()
        #expect(emulator.state == .online && emulator.isEmulator && emulator.avdName == avd)
        #expect(try await android.emulators.start(avd) == emulator, "a second start finds it")
        #expect(try await android.devices.list().contains(emulator))
        let device = try #require(try await android.emulators.list().first { $0.name == avd })
        #expect(device.emulator == emulator)
        let info = try await android.devices.info(of: emulator)
        #expect(info.apiLevel == device.apiLevel)
        #expect(!info.androidVersion.isEmpty && !info.model.isEmpty)
        try await android.devices.waitUntilBooted(emulator)
    }

    @Test func theScreenIsReadAndRecorded() async throws {
        let emulator = try await emulator()
        #expect(try await android.screen.screenshot(of: emulator).starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))

        let file = FileManager.default.temporaryDirectory.appending(path: "AndroidWrapperLive-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        let recording = try await android.screen.startRecording(of: emulator, to: file)
        try await android.apps.launch("com.android.settings", on: emulator)
        try await Task.sleep(for: .seconds(2))
        try await recording.stop()
        // A video that wasn't completed has no "moov".
        let video = try Data(contentsOf: file)
        #expect(video.firstRange(of: Data("ftyp".utf8)) != nil && video.firstRange(of: Data("moov".utf8)) != nil)
        #expect(try await android.files.list("/data/local/tmp", on: emulator).allSatisfy { !$0.name.hasPrefix("AndroidWrapper-") })
    }

    @Test func aRecordingEndsAtItsTimeLimit() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "AndroidWrapperLive-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        let recording = try await android.screen.startRecording(of: try await emulator(), to: file, options: .init(timeLimit: 2, bitRate: 4_000_000))
        try await Task.sleep(for: .seconds(6))
        try await recording.stop()
        #expect(try Data(contentsOf: file).firstRange(of: Data("moov".utf8)) != nil)
    }

    @Test func filesGoThereAndBack() async throws {
        let emulator = try await emulator()
        let files = android.files
        let top = "/data/local/tmp/AndroidWrapperLive-\(UUID().uuidString)"
        let here = FileManager.default.temporaryDirectory.appending(path: "AndroidWrapperLive-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: here) }
        try await files.makeFolder(top, on: emulator)
        do {
            for name in hostileNames {
                try Data("hello \(name)".utf8).write(to: here)
                try await files.push(here, to: "\(top)/\(name)", on: emulator)
            }
            let entries = try await files.list(top, on: emulator)
            #expect(entries.map(\.name) == hostileNames.sorted())
            for entry in entries {
                #expect(entry.kind == .file && entry.size > 6)
                #expect(try await files.read(entry.path, on: emulator) == Data("hello \(entry.name)".utf8))
                try await files.pull(entry.path, from: emulator, to: here)
                #expect(try Data(contentsOf: here) == Data("hello \(entry.name)".utf8))
                try await files.delete(entry.path, on: emulator)
            }
            #expect(try await files.list(top, on: emulator).isEmpty)
        } catch {
            try? await files.delete(top, on: emulator)
            throw error
        }
        try await files.delete(top, on: emulator)
        await #expect(throws: Android.Error.notFound) { try await files.list(top, on: emulator) }
        // A link to a folder, and a folder that Android lists with some entries hidden.
        #expect(try await files.list("/sdcard", on: emulator).contains { $0.name == "Download" && $0.kind == .folder })
        #expect(try await files.list("/", on: emulator).contains { $0.name == "sdcard" && $0.kind == .link })
    }

    @Test func appsAreOpenedAndMissingOnesAreNotFound() async throws {
        let emulator = try await emulator()
        let apps = android.apps
        let settings = "com.android.settings"
        #expect(try await apps.list(on: emulator, includingSystem: true).contains(settings))
        #expect(try await !apps.list(on: emulator).contains(settings))
        try await apps.launch(settings, on: emulator)
        try await apps.forceStop(settings, on: emulator)
        let missing = "com.example.androidwrapper.missing"
        await #expect(throws: Android.Error.notFound) { try await apps.launch(missing, on: emulator) }
        await #expect(throws: Android.Error.notFound) { try await apps.forceStop(missing, on: emulator) }
        await #expect(throws: Android.Error.notFound) { try await apps.clearData(of: missing, on: emulator) }
        await #expect(throws: Android.Error.notFound) { try await apps.uninstall(missing, from: emulator) }
        await #expect(throws: Android.Error.notFound) { try await apps.install(URL(filePath: "/no/such.apk"), on: emulator) }
        await #expect(throws: Android.Error.notFound) { try await apps.open(URL(string: "androidwrapper-missing://x")!, on: emulator) }
    }

    @Test func aSnapshotIsSavedLoadedAndDeleted() async throws {
        let emulator = try await emulator()
        let emulators = android.emulators
        let name = "AndroidWrapperLive"
        try await emulators.saveSnapshot(name, of: emulator)
        #expect(try await emulators.snapshots(of: emulator).contains(name))
        try await emulators.loadSnapshot(name, on: emulator)
        #expect(try await android.devices.info(of: emulator).apiLevel > 0, "adb reaches it again")
        try await emulators.deleteSnapshot(name, of: emulator)
        #expect(try await !emulators.snapshots(of: emulator).contains(name))
        await #expect(throws: Android.Error.notFound) { try await emulators.loadSnapshot(name, on: emulator) }
        await #expect(throws: Android.Error.notFound) { try await emulators.deleteSnapshot(name, of: emulator) }
    }

    @Test func rootOpensEveryFolderUnlessTheImageHasGooglePlay() async throws {
        let emulator = try await emulator()
        do {
            try await android.devices.enableRoot(on: emulator)
            #expect(try await !android.files.list("/data/data", on: emulator).isEmpty)
        } catch Android.Error.rootRefused {
            await #expect(throws: Android.Error.permissionDenied) { try await android.files.list("/data/data", on: emulator) }
        }
    }

    @Test func aRebootEndsWithAndroidStarted() async throws {
        let emulator = try await emulator()
        try await android.devices.reboot(emulator)
        #expect(try await android.screen.screenshot(of: emulator).count > 8)
    }

    @Test func aStoppedEmulatorIsNoLongerListedAndStartsAgainAtOnce() async throws {
        let emulator = try await emulator()
        try await android.emulators.shutDown(emulator)
        #expect(try await !android.devices.list().contains { $0.serial == emulator.serial })
        #expect(try await android.emulators.list().first { $0.name == avd }?.emulator == nil)

        // The old one may still hold the AVD.
        let again = try await android.emulators.start(avd)
        try await android.emulators.shutDown(again)
        // Its process may need a moment more.
        try await Task.sleep(for: .seconds(5))
        await #expect(throws: Android.Error.notFound) { try await android.emulators.shutDown(again) }
    }
}
