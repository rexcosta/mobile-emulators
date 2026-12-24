import Foundation

extension Android {
    /// How long the client waits, in seconds. Start from `defaults` and change only what you need. A time under 1 second,
    /// or NaN, becomes 1 second, and `.infinity` means no limit. A call that runs out of time throws `timedOut`.
    public struct Settings: Sendable, Hashable {
        /// Each quick command, such as listing devices or taking a screenshot. A call can run several. 30 seconds by
        /// default.
        public var timeout: TimeInterval { didSet { timeout = timeout.asTimeLimit } }
        /// How long `start`, `waitUntilBooted`, `reboot` and `loadSnapshot` wait for Android to be ready. 5 minutes by
        /// default.
        public var bootTimeout: TimeInterval { didSet { bootTimeout = bootTimeout.asTimeLimit } }
        /// Commands that can take long: copies, reading and deleting files, installing and uninstalling apps, saving and
        /// deleting snapshots, and `shutDown`, because the emulator saves its state first. 10 minutes by default.
        public var longTimeout: TimeInterval { didSet { longTimeout = longTimeout.asTimeLimit } }

        public init(timeout: TimeInterval = 30, bootTimeout: TimeInterval = 300, longTimeout: TimeInterval = 600) {
            self.timeout = timeout.asTimeLimit
            self.bootTimeout = bootTimeout.asTimeLimit
            self.longTimeout = longTimeout.asTimeLimit
        }

        public static let defaults = Settings()
    }
}
