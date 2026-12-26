extension Android {
    /// An emulator or a phone that adb sees.
    public struct Device: Sendable, Hashable, Identifiable {
        /// What adb says about a device.
        public enum State: Sendable, Hashable {
            /// adb can use it: "device" in `adb devices`. Android may still be starting: see
            /// `DevicesClient.waitUntilBooted`.
            case online
            /// adb can't reach it yet, or lost it.
            case offline
            /// A phone that hasn't allowed this Mac yet: unlock it and accept the USB debugging question.
            case unauthorized
            /// Another state, in adb's word, such as "bootloader" or "recovery".
            case other(String)
        }

        /// adb's name for the device, which every call passes on with `-s`: "emulator-5554" for an emulator, the
        /// serial number for a phone. An emulator's is only its port, and the next emulator can get the same one. So a
        /// call checks that the one at that port still runs `avdName`, and throws `notFound` if it doesn't. One that gives
        /// no answer could be another one that is starting: the call throws `notReady` or `timedOut` then.
        public let serial: String
        public let state: State
        public let isEmulator: Bool
        /// The AVD that an emulator runs, such as "Pixel_9_API_36". nil for a phone, and for an emulator that doesn't
        /// say, such as one that is starting: then a call reaches whichever emulator has its port.
        public let avdName: String?
        /// The model as adb lists it, such as "Pixel_8". nil when adb doesn't say.
        public let model: String?

        public var id: String { serial }

        public init(serial: String, state: State, isEmulator: Bool, avdName: String?, model: String?) {
            self.serial = serial
            self.state = state
            self.isEmulator = isEmulator
            self.avdName = avdName
            self.model = model
        }
    }

    /// What a device runs, from its system properties (`getprop`).
    public struct DeviceInfo: Sendable, Hashable {
        /// Such as "15".
        public let androidVersion: String
        /// Such as 35.
        public let apiLevel: Int
        /// Such as "Google".
        public let manufacturer: String
        /// Such as "Pixel 8".
        public let model: String

        public init(androidVersion: String, apiLevel: Int, manufacturer: String, model: String) {
            self.androidVersion = androidVersion
            self.apiLevel = apiLevel
            self.manufacturer = manufacturer
            self.model = model
        }
    }

    /// The emulators and phones that adb sees. A device that isn't online throws `notReady`.
    public protocol DevicesClient: Sendable {
        /// Every device adb sees, ready or not: `adb devices -l`. Starts adb's server first when it isn't running.
        func list() async throws(Error) -> [Device]
        func info(of device: Device) async throws(Error) -> DeviceInfo
        /// Returns once Android has finished starting (`sys.boot_completed`), and at once when it already has. Waits
        /// up to the boot time limit of the settings.
        func waitUntilBooted(_ device: Device) async throws(Error)
        /// Restarts Android and waits until it has started again: `adb reboot`, then `waitUntilBooted`.
        func reboot(_ device: Device) async throws(Error)
        /// Restarts adb on the device as root (`adb root`), and waits until adb sees the device again. Then
        /// `FilesClient` reaches every folder, the private folders of apps included. Images with Google Play, and
        /// most phones, are release builds: they throw `rootRefused`.
        func enableRoot(on device: Device) async throws(Error)
    }
}
