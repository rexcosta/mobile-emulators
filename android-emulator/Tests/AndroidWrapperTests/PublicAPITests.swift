import AndroidWrapper
import Foundation
import Testing

// Without @testable: only what an app can use.

/// An app's own stand-in for one area, as its tests would write it.
private struct FakeScreen: Android.ScreenClient {
    struct FakeRecording: Android.Recording {
        var device: Android.Device
        var file: URL
        func stop() async throws(Android.Error) { throw .notSupported("stop()") }
    }

    var png = Data()
    func screenshot(of device: Android.Device) async throws(Android.Error) -> Data { png }
    func startRecording(of device: Android.Device, to file: URL, options: Android.RecordingOptions) async throws(Android.Error) -> any Android.Recording {
        guard options == .defaults else { throw .failed("not the defaults") }
        return FakeRecording(device: device, file: file)
    }
}

private struct FakeEmulators: Android.EmulatorsClient {
    var emulator: Android.Device
    func list() async throws(Android.Error) -> [Android.VirtualDevice] { [] }
    func start(_ name: String, options: Android.StartOptions) async throws(Android.Error) -> Android.Device {
        guard options == .defaults else { throw .failed("not the defaults") }
        return emulator
    }
    func shutDown(_ emulator: Android.Device) async throws(Android.Error) {}
    func snapshots(of emulator: Android.Device) async throws(Android.Error) -> [String] { [] }
    func saveSnapshot(_ name: String, of emulator: Android.Device) async throws(Android.Error) {}
    func loadSnapshot(_ name: String, on emulator: Android.Device) async throws(Android.Error) {}
    func deleteSnapshot(_ name: String, of emulator: Android.Device) async throws(Android.Error) {}
}

private struct FakeApps: Android.AppsClient {
    func list(on device: Android.Device, includingSystem: Bool) async throws(Android.Error) -> [String] { includingSystem ? ["android"] : ["com.example.app"] }
    func install(_ apk: URL, on device: Android.Device) async throws(Android.Error) {}
    func uninstall(_ packageName: String, from device: Android.Device) async throws(Android.Error) {}
    func launch(_ packageName: String, on device: Android.Device) async throws(Android.Error) {}
    func forceStop(_ packageName: String, on device: Android.Device) async throws(Android.Error) {}
    func clearData(of packageName: String, on device: Android.Device) async throws(Android.Error) {}
    func open(_ url: URL, on device: Android.Device) async throws(Android.Error) {}
}

@MainActor @Suite struct PublicAPITests {
    private let device = Android.Device(serial: "emulator-5554", state: .online, isEmulator: true, avdName: "Pixel_9_API_36", model: nil)

    @Test func anAppFakesOneAreaAndTheShorterCallsUseTheDefaults() async throws {
        let screen: any Android.ScreenClient = FakeScreen(png: Data([1, 2]))
        #expect(try await screen.screenshot(of: device) == Data([1, 2]))
        #expect(try await screen.startRecording(of: device, to: URL(filePath: "/tmp/demo.mp4")).file.path == "/tmp/demo.mp4")
        let emulators: any Android.EmulatorsClient = FakeEmulators(emulator: device)
        #expect(try await emulators.start("Pixel_9_API_36") == device)
        let apps: any Android.AppsClient = FakeApps()
        #expect(try await apps.list(on: device) == ["com.example.app"])
    }

    @Test func aCatchGetsAnAndroidError() async {
        do {
            try await FakeScreen().startRecording(of: device, to: URL(filePath: "/tmp/demo.mp4")).stop()
            Issue.record("stop() should throw")
        } catch {
            #expect(error.message == "stop() is not supported")
        }
    }

    @Test func anAppMakesEveryModel() {
        #expect(device.id == "emulator-5554")
        #expect(Android.VirtualDevice(name: "A", displayName: nil, apiLevel: 36, hasGooglePlay: true, emulator: device).id == "A")
        #expect(Android.DeviceInfo(androidVersion: "15", apiLevel: 35, manufacturer: "Google", model: "Pixel 8").apiLevel == 35)
        #expect(Android.FileEntry(name: "a", path: "/sdcard/a", kind: .file, size: 1, modified: .distantPast).id == "/sdcard/a")
        #expect(Android.Tools(adb: nil, emulator: nil).adb == nil)
        #expect(Android.StartOptions() == .defaults)
        #expect(Android.StartOptions(showsWindow: false) != .defaults)
        #expect(Android.RecordingOptions(timeLimit: 5) != .defaults)
        let client: any Android.Client = Android.client(settings: Android.Settings(timeout: 5))
        #expect(client.tools == Android.client().tools)
    }

    /// The example of the API's doc, only compiled: it would start a real emulator.
    private func example() async {
        let android = Android.client()
        do {
            let pixel = try await android.emulators.start("Pixel_9_API_36")
            let png = try await android.screen.screenshot(of: pixel)
            print("Screenshot: \(png.count) bytes")

            let recording = try await android.screen.startRecording(of: pixel, to: URL(filePath: "/tmp/demo.mp4"))
            try await android.apps.open(URL(string: "myapp://settings")!, on: pixel)
            try await recording.stop()

            for entry in try await android.files.list("/sdcard/Download", on: pixel) {
                print(entry.kind == .folder ? "\(entry.name)/" : entry.name)
            }
            try await android.emulators.shutDown(pixel)
        } catch {
            print(error.isSetupProblem ? "Install Android Studio first" : error.message)
        }
    }
}
