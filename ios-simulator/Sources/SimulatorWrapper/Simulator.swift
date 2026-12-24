import Foundation

/// The simulators of the Xcode on this Mac, run through its `simctl`.
public enum Simulator {
    /// A client that runs the simctl of the Xcode installed on this Mac, with these time limits (see `Settings`).
    public static func client(settings: Settings = .defaults) -> any Client {
        SimctlCommandLine(settings: settings)
    }
}

extension Simulator {
    // Inside `extension Simulator`, `Error` is `Simulator.Error`.
    /// What can be done with the simulators on this Mac. A method names a device by its UDID, `Device.id`.
    public protocol Client: Sendable {
        /// Whether Xcode, with its simctl, is on this Mac. Looks at the disk only: the Command Line Tools don't have
        /// simctl.
        var isInstalled: Bool { get }

        /// Every device simctl knows, available or not, sorted by OS and then by name.
        func devices() async throws(Error) -> [Device]

        /// Boots the device and waits until it has finished starting. Its screen shows the Apple logo for some seconds
        /// more: see `waitForHomeScreen(on:)`. A booted device is not an error. The device has no window until Xcode's
        /// Device Hub is opened (Simulator.app in older versions).
        func boot(_ device: Device.ID) async throws(Error)
        /// Shuts the device down. A device that is already shut down is not an error.
        func shutdown(_ device: Device.ID) async throws(Error)
        /// Shuts down every booted device.
        func shutdownAll() async throws(Error)
        /// Shuts the device down, then boots it and waits until it has finished starting. A device that is shut down
        /// just boots.
        func reboot(_ device: Device.ID) async throws(Error)
        /// Waits until the Apple logo is gone and the home screen shows, after a `boot` or a `reboot`. Its wallpaper,
        /// icons and widgets may still be loading. A device that has been on for longer is not an error, whatever it
        /// shows. The device must be booted.
        func waitForHomeScreen(on device: Device.ID) async throws(Error)

        /// Saves what a screen of the device shows to `file`, replacing any file there. The device must be booted.
        func screenshot(of device: Device.ID, screen: Screen, to file: URL, format: ImageFormat) async throws(Error)
        /// Starts recording a screen of the device to `file`, a QuickTime movie, replacing any file there. Returns once
        /// it records, and the recording goes on until its `stop()`. A device takes one recording at a time. The device
        /// must be booted.
        func startRecording(
            of device: Device.ID, screen: Screen, to file: URL, codec: VideoCodec
        ) async throws(Error) -> any Recording

        /// The apps installed on the device, the system's own included, sorted by name. The device must be booted.
        func apps(on device: Device.ID) async throws(Error) -> [App]
        /// The folder on this Mac that holds `container` of an installed app. `FileManager` can read it. The device
        /// must be booted.
        func container(_ container: Container, ofApp bundleID: String, on device: Device.ID) async throws(Error) -> URL
    }

    /// A screen recording that is still going.
    ///
    /// Releasing it, or quitting the app, stops the recording too, but without waiting: call `stop()` to know that the
    /// movie is complete.
    public protocol Recording: Sendable {
        /// The movie it writes.
        var file: URL { get }
        /// Ends the recording and waits until the movie is complete, also when its task is cancelled. Throws what went
        /// wrong if the recording ended early, such as when the device shut down: the movie may still have what was
        /// recorded until then. A second call ends as the first did.
        func stop() async throws(Error)
    }
}

// Calls that came later. A client from before them, such as an app's fake, still compiles.
extension Simulator.Client {
    public func waitForHomeScreen(on device: Simulator.Device.ID) async throws(Simulator.Error) {
        throw .notSupported("waitForHomeScreen(on:)")
    }
}

// The defaults: the outer screen, a PNG, and simctl's own codec. A requirement can't have default arguments, and an
// extension method with a requirement's full signature would become its default implementation, and call itself.
extension Simulator.Client {
    /// Of the outer screen: the only one, except on an iPhone Duo.
    public func screenshot(
        of device: Simulator.Device.ID, to file: URL, format: Simulator.ImageFormat = .png
    ) async throws(Simulator.Error) {
        try await screenshot(of: device, screen: .outer, to: file, format: format)
    }

    /// A PNG.
    public func screenshot(
        of device: Simulator.Device.ID, screen: Simulator.Screen, to file: URL
    ) async throws(Simulator.Error) {
        try await screenshot(of: device, screen: screen, to: file, format: .png)
    }

    /// Of the outer screen: the only one, except on an iPhone Duo. In HEVC, simctl's default, or in `codec`.
    public func startRecording(
        of device: Simulator.Device.ID, to file: URL, codec: Simulator.VideoCodec = .hevc
    ) async throws(Simulator.Error) -> any Simulator.Recording {
        try await startRecording(of: device, screen: .outer, to: file, codec: codec)
    }

    /// In HEVC, simctl's default.
    public func startRecording(
        of device: Simulator.Device.ID, screen: Simulator.Screen, to file: URL
    ) async throws(Simulator.Error) -> any Simulator.Recording {
        try await startRecording(of: device, screen: screen, to: file, codec: .hevc)
    }
}

extension Simulator {
    /// Which folder of an installed app `container(_:ofApp:on:)` gives.
    public enum Container: Sendable, Hashable {
        /// The .app bundle. The app can't write to it.
        case bundle
        /// The app's own files: Documents, Library and tmp.
        case data
        /// An app group the app shares with its extensions, by the group's identifier, such as "group.com.example.app".
        case group(String)
    }

    /// Which screen of a device. Only an iPhone Duo has two, and the one that is off is black.
    public enum Screen: Sendable, Hashable, CaseIterable {
        /// The only screen of every other device. On an iPhone Duo it is on while the phone is closed, which is how it
        /// starts.
        case outer
        /// The one inside an iPhone Duo: it is on while the phone is open. Only Xcode's Device Hub can open it.
        case inner
    }

    /// The file type of a screenshot.
    public enum ImageFormat: Sendable, Hashable, CaseIterable { case png, jpeg, tiff, bmp, gif }

    /// How a recording is compressed. HEVC makes smaller files; H.264 plays in more players and on more sites.
    public enum VideoCodec: Sendable, Hashable, CaseIterable { case hevc, h264 }
}
