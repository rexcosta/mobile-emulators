import Foundation

extension Android {
    /// An Android Virtual Device (AVD): a phone or a tablet that the emulator can run.
    public struct VirtualDevice: Sendable, Hashable, Identifiable {
        /// The name that `start` takes, such as "Pixel_9_API_36".
        public let name: String
        /// The name Android Studio shows, such as "Pixel 9 API 36". nil when the AVD has none.
        public let displayName: String?
        /// The API level of its system image, such as 36. nil when it can't be read.
        public let apiLevel: Int?
        /// Whether its system image has Google Play. Those images refuse root. nil when it can't be read.
        public let hasGooglePlay: Bool?
        /// The emulator that runs it now; nil when it isn't running.
        public let emulator: Device?

        public var id: String { name }

        public init(name: String, displayName: String?, apiLevel: Int?, hasGooglePlay: Bool?, emulator: Device?) {
            self.name = name
            self.displayName = displayName
            self.apiLevel = apiLevel
            self.hasGooglePlay = hasGooglePlay
            self.emulator = emulator
        }
    }

    /// How `EmulatorsClient.start` starts an AVD. Start from `defaults` and change only what you need.
    public struct StartOptions: Sendable, Hashable {
        /// Whether the emulator shows its window. Off (`-no-window`) suits tests and CI. On by default.
        public var showsWindow: Bool
        /// Starts Android from scratch instead of from the quick-boot snapshot (`-no-snapshot-load`). Off by default.
        public var coldBoot: Bool
        /// Erases the device's data first, as on a new phone (`-wipe-data`). Off by default.
        public var wipesData: Bool
        /// More emulator options, passed one by one after the others, such as `["-gpu", "host"]`. None by default.
        public var extraArguments: [String]

        public init(showsWindow: Bool = true, coldBoot: Bool = false, wipesData: Bool = false, extraArguments: [String] = []) {
            self.showsWindow = showsWindow
            self.coldBoot = coldBoot
            self.wipesData = wipesData
            self.extraArguments = extraArguments
        }

        /// A window, a quick boot, and the data kept.
        public static let defaults = StartOptions()
    }

    /// The AVDs on this Mac, and the emulators that run them. A method that takes an emulator throws
    /// `notAnEmulator` for a phone.
    public protocol EmulatorsClient: Sendable {
        /// Every AVD, each with the emulator that runs it, if one does: `emulator -list-avds`.
        func list() async throws(Error) -> [VirtualDevice]
        /// Starts an AVD and waits until Android has started, up to the boot time limit of the settings. The emulator
        /// keeps running after the call, also when that is cancelled or runs out of time, and after the app quits. An
        /// AVD that runs already isn't started twice: you get its emulator.
        func start(_ name: String, options: StartOptions) async throws(Error) -> Device
        /// Stops an emulator (`adb emu kill`), and waits until adb no longer lists it.
        func shutDown(_ emulator: Device) async throws(Error)
        /// The names of the snapshots saved for the emulator's AVD: `adb emu avd snapshot list`.
        func snapshots(of emulator: Device) async throws(Error) -> [String]
        /// Saves the emulator's state now, and replaces a snapshot of the same name. A name has letters, digits, ".",
        /// "_" and "-".
        func saveSnapshot(_ name: String, of emulator: Device) async throws(Error)
        /// Puts the emulator back in the state of a snapshot.
        func loadSnapshot(_ name: String, on emulator: Device) async throws(Error)
        func deleteSnapshot(_ name: String, of emulator: Device) async throws(Error)
    }
}
