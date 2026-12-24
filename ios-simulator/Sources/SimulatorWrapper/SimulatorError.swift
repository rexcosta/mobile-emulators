extension Simulator {
    /// What every method of `Simulator.Client` and `Simulator.Recording` throws.
    public enum Error: Swift.Error, Equatable {
        /// Xcode is not on this Mac. The Command Line Tools alone don't have simctl.
        case xcodeMissing
        /// No device has this UDID: it may have been deleted.
        case deviceNotFound
        /// The device has to be booted for this, and it isn't.
        case notBooted
        /// The app is not installed on the device, or it has no such container.
        case appNotFound
        /// No answer in time: simctl may still have done part of it.
        case timedOut
        /// A method added later that this client doesn't implement. Names the method.
        case notSupported(String)
        /// The task was cancelled.
        case cancelled
        /// Anything else: simctl's words, and the error underneath when there is one.
        case failed(String, underlying: (any Swift.Error)? = nil)

        /// Words an app can show to people.
        public var message: String {
            switch self {
            case .xcodeMissing: "Xcode is not installed"
            case .deviceNotFound: "There is no simulator with this UDID"
            case .notBooted: "The simulator is not booted"
            case .appNotFound: "The app is not installed on this simulator, or has no such container"
            case .timedOut: "simctl took too long"
            case .notSupported(let method): "\(method) is not supported"
            case .cancelled: "Cancelled"
            case .failed(let message, _): message
            }
        }

        /// Compares the case and the message. `underlying` is left out: errors can't be compared. There is an arm for
        /// each case and no `default`, so a new case can't be forgotten here.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case (.xcodeMissing, .xcodeMissing), (.deviceNotFound, .deviceNotFound), (.notBooted, .notBooted),
                 (.appNotFound, .appNotFound), (.timedOut, .timedOut), (.cancelled, .cancelled):
                true
            case (.notSupported(let a), .notSupported(let b)), (.failed(let a, _), .failed(let b, _)):
                a == b
            case (.xcodeMissing, _), (.deviceNotFound, _), (.notBooted, _), (.appNotFound, _), (.timedOut, _),
                 (.notSupported, _), (.cancelled, _), (.failed, _):
                false
            }
        }
    }
}
