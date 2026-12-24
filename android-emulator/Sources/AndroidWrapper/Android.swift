import Foundation

/// Android's tools on this Mac, adb and the emulator, for emulators and phones alike. A device needs Android 7 or later:
/// before it, adb doesn't tell whether a command on the device failed.
public enum Android {
    /// A client that runs the adb and the emulator installed on this Mac, with these time limits (see `Settings`).
    public static func client(settings: Settings = .defaults) -> any Client {
        CommandLineClient(settings: settings)
    }
}

extension Android {
    /// Every area of the package. Pass your code the area it uses, such as `any Android.ScreenClient`, so that its
    /// tests can fake that one alone.
    public protocol Client: Sendable {
        /// Where adb and the emulator are. Looks at the disk only.
        var tools: Tools { get }
        var devices: any DevicesClient { get }
        var emulators: any EmulatorsClient { get }
        var screen: any ScreenClient { get }
        var files: any FilesClient { get }
        var apps: any AppsClient { get }
    }

    /// Where the Android tools are on this Mac. An app started from the Finder doesn't get the shell's PATH, so the
    /// SDK is looked for in ANDROID_HOME, then ANDROID_SDK_ROOT, then ~/Library/Android/sdk, where Android Studio puts
    /// it, then /Library/Android/sdk, for every user of the Mac. When only one of those two has both tools, it goes
    /// first. adb may also come from Homebrew.
    public struct Tools: Sendable, Hashable {
        /// nil when there is none: calls throw `adbMissing`.
        public let adb: URL?
        /// nil when the SDK has no emulator: `EmulatorsClient` throws `emulatorMissing`.
        public let emulator: URL?

        public init(adb: URL?, emulator: URL?) {
            self.adb = adb
            self.emulator = emulator
        }
    }
}
