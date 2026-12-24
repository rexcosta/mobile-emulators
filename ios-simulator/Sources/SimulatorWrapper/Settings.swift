import Foundation

extension Simulator {
    /// How long the client waits, in seconds. Start from `defaults` and change only what you need. A time under 1 second,
    /// or NaN, becomes 1 second, and `.infinity` means no limit. A call that runs out of time throws `timedOut`.
    public struct Settings: Sendable, Hashable {
        /// Each quick command, such as listing the devices or taking a screenshot. 30 seconds by default.
        public var timeout: TimeInterval { didSet { timeout = timeout.asTimeLimit } }
        /// `boot`, `shutdown`, `shutdownAll`, `reboot` and `waitForHomeScreen`, and how long the end of a recording may
        /// take. 5 minutes by default.
        public var longTimeout: TimeInterval { didSet { longTimeout = longTimeout.asTimeLimit } }

        public init(timeout: TimeInterval = 30, longTimeout: TimeInterval = 300) {
            self.timeout = timeout.asTimeLimit
            self.longTimeout = longTimeout.asTimeLimit
        }

        public static let defaults = Settings()
    }
}
