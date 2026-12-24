import Foundation

// A requirement can't have default arguments, and an extension method with a requirement's full signature would
// become its default implementation, and call itself.

extension Android.EmulatorsClient {
    /// Starts an AVD with its window, from its quick-boot snapshot.
    public func start(_ name: String) async throws(Android.Error) -> Android.Device {
        try await start(name, options: .defaults)
    }
}

extension Android.ScreenClient {
    /// Records until `stop()`, at Android's bit rate.
    public func startRecording(of device: Android.Device, to file: URL) async throws(Android.Error) -> any Android.Recording {
        try await startRecording(of: device, to: file, options: .defaults)
    }
}

extension Android.AppsClient {
    /// The apps that aren't part of Android.
    public func list(on device: Android.Device) async throws(Android.Error) -> [String] {
        try await list(on: device, includingSystem: false)
    }
}
