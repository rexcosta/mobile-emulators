import Foundation
import SimulatorWrapper
import Testing

// Without @testable: only what an app can use.

/// An app's own stand-in for the client, as its tests would write it.
private struct FakeSimulators: Simulator.Client {
    struct FakeRecording: Simulator.Recording {
        var file: URL
        func stop() async throws(Simulator.Error) { throw .notSupported("stop()") }
    }

    var isInstalled = true
    var all: [Simulator.Device] = []
    /// What it was asked to see.
    let screens = Received<String>()

    func devices() async throws(Simulator.Error) -> [Simulator.Device] { all }
    func boot(_ device: Simulator.Device.ID) async throws(Simulator.Error) {}
    func shutdown(_ device: Simulator.Device.ID) async throws(Simulator.Error) {}
    func shutdownAll() async throws(Simulator.Error) {}
    func reboot(_ device: Simulator.Device.ID) async throws(Simulator.Error) {}
    func screenshot(
        of device: Simulator.Device.ID, screen: Simulator.Screen, to file: URL, format: Simulator.ImageFormat
    ) async throws(Simulator.Error) {
        screens.add("\(screen) \(format)")
    }
    func startRecording(
        of device: Simulator.Device.ID, screen: Simulator.Screen, to file: URL, codec: Simulator.VideoCodec
    ) async throws(Simulator.Error) -> any Simulator.Recording {
        screens.add("\(screen) \(codec)")
        return FakeRecording(file: file)
    }
    func apps(on device: Simulator.Device.ID) async throws(Simulator.Error) -> [Simulator.App] { [] }
    func container(
        _ container: Simulator.Container, ofApp bundleID: String, on device: Simulator.Device.ID
    ) async throws(Simulator.Error) -> URL { URL(filePath: "/\(bundleID)") }
}

@MainActor @Suite struct PublicAPITests {
    private let device = Simulator.Device(
        id: UUID(), name: "iPhone 17", state: .booted,
        runtime: Simulator.Runtime(identifier: "com.apple.CoreSimulator.SimRuntime.iOS-27-2", name: "iOS 27.2"),
        deviceType: nil, isAvailable: true, dataFolder: URL(filePath: "/tmp/data", directoryHint: .isDirectory)
    )

    @Test func anAppFakesTheClientAndTheShorterCallsUseTheDefaults() async throws {
        let fake = FakeSimulators(all: [device])
        let simulators: any Simulator.Client = fake
        #expect(try await simulators.devices() == [device])

        let file = URL(filePath: "/tmp/a")
        try await simulators.screenshot(of: device.id, to: file)
        try await simulators.screenshot(of: device.id, to: file, format: .gif)
        try await simulators.screenshot(of: device.id, screen: .inner, to: file)
        #expect(try await simulators.startRecording(of: device.id, to: file).file == file)
        _ = try await simulators.startRecording(of: device.id, to: file, codec: .h264)
        _ = try await simulators.startRecording(of: device.id, screen: .inner, to: file)
        #expect(fake.screens.values == ["outer png", "outer gif", "inner png", "outer hevc", "outer h264", "inner hevc"])
    }

    /// This one has it from before the package had `waitForHomeScreen`.
    @Test func aFakeWithoutANewerCallStillCompiles() async {
        await #expect(throws: Simulator.Error.notSupported("waitForHomeScreen(on:)")) {
            try await FakeSimulators().waitForHomeScreen(on: device.id)
        }
    }

    @Test func aCatchGetsASimulatorError() async {
        do {
            try await FakeSimulators().startRecording(of: device.id, to: URL(filePath: "/tmp/demo.mov")).stop()
            Issue.record("stop() should throw")
        } catch {
            #expect(error.message == "stop() is not supported")
        }
    }

    @Test func anAppMakesEveryModel() {
        #expect(device.runtime.name == "iOS 27.2")
        #expect(device.lastStarted == nil, "a device from before the package had it still compiles")
        #expect(Simulator.App(bundleID: "com.example.app", name: "App", isSystemApp: false, dataContainer: nil, groupContainers: [:]).id == "com.example.app")
        #expect(Simulator.Settings() == .defaults)
        #expect(Simulator.Settings(timeout: 5) != .defaults)
        #expect(Simulator.Screen.allCases == [.outer, .inner])
        #expect(Simulator.ImageFormat.allCases == [.png, .jpeg, .tiff, .bmp, .gif])
        #expect(Simulator.VideoCodec.allCases == [.hevc, .h264])
        let client: any Simulator.Client = Simulator.client(settings: Simulator.Settings(timeout: 5))
        #expect(client.isInstalled == Simulator.client().isInstalled)
    }

    /// The README's examples, only compiled: they would boot one of the person's simulators.
    private func example() async {
        let simulators = Simulator.client()
        do {
            guard let phone = try await simulators.devices().last(where: { $0.isAvailable && $0.name == "iPhone 17" }) else { return }
            try await simulators.boot(phone.id)
            try await simulators.waitForHomeScreen(on: phone.id)
            try await simulators.screenshot(of: phone.id, to: URL(filePath: "/tmp/home.png"))

            let recording = try await simulators.startRecording(of: phone.id, to: URL(filePath: "/tmp/demo.mov"))
            // …use the app…
            try await recording.stop()

            for app in try await simulators.apps(on: phone.id) where !app.isSystemApp {
                print(app.name, app.dataContainer?.path ?? "has no data")
            }
            try await simulators.shutdown(phone.id)

            let duo = phone
            try await simulators.screenshot(of: duo.id, screen: .inner, to: URL(filePath: "/tmp/inner.png"))
        } catch {
            // `error` is a Simulator.Error.
            print(error == .xcodeMissing ? "Install Xcode first" : error.message)
        }
    }
}
