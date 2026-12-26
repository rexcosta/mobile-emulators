import Foundation

extension Simulator {
    /// A simulated device, as `devices()` gives it.
    public struct Device: Sendable, Hashable, Identifiable {
        public enum State: Sendable, Hashable {
            case shutdown, booting, booted, shuttingDown
            /// A state without a case here, in simctl's words, such as "Creating".
            case other(String)
        }

        /// The UDID: every method names the device by it.
        public let id: UUID
        /// The name it was given, such as "iPhone 17 Pro". Two devices can have the same name.
        public let name: String
        public let state: State
        /// The OS it runs.
        public let runtime: Runtime
        /// Its model, such as `com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro`; nil when Xcode no longer has it.
        public let deviceType: String?
        /// Whether it can boot. A device whose OS was removed from Xcode can't.
        public let isAvailable: Bool
        /// The device's own disk: a folder on this Mac, which `FileManager` can read.
        public let dataFolder: URL
        /// When it last started, to the second; nil when it never did, or was erased since. Only a start changes it. So it tells
        /// of a restart between two calls of `devices()`, which the state doesn't: it is `booted` in both. A restart ends a
        /// recording.
        public let lastStarted: Date?

        public init(
            id: UUID, name: String, state: State, runtime: Runtime, deviceType: String?, isAvailable: Bool, dataFolder: URL,
            lastStarted: Date? = nil
        ) {
            self.id = id
            self.name = name
            self.state = state
            self.runtime = runtime
            self.deviceType = deviceType
            self.isAvailable = isAvailable
            self.dataFolder = dataFolder
            self.lastStarted = lastStarted
        }
    }

    /// An OS that devices run.
    public struct Runtime: Sendable, Hashable {
        /// Such as `com.apple.CoreSimulator.SimRuntime.iOS-26-1`.
        public let identifier: String
        /// Such as "iOS 26.1". For an OS that is no longer installed, it is read from the identifier.
        public let name: String

        public init(identifier: String, name: String) {
            self.identifier = identifier
            self.name = name
        }
    }

    /// An app installed on a device, as `apps(on:)` gives it.
    public struct App: Sendable, Hashable, Identifiable {
        /// Such as "com.example.app".
        public let bundleID: String
        /// The name under its icon.
        public let name: String
        /// Whether it comes with the OS, like Safari, rather than being installed.
        public let isSystemApp: Bool
        /// The app's own files (Documents, Library and tmp): a folder on this Mac. nil when it has none.
        public let dataContainer: URL?
        /// The app groups it shares with its extensions, by identifier: folders on this Mac.
        public let groupContainers: [String: URL]

        public var id: String { bundleID }

        public init(bundleID: String, name: String, isSystemApp: Bool, dataContainer: URL?, groupContainers: [String: URL]) {
            self.bundleID = bundleID
            self.name = name
            self.isSystemApp = isSystemApp
            self.dataContainer = dataContainer
            self.groupContainers = groupContainers
        }
    }
}
