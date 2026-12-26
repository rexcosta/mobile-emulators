extension Android {
    /// What every method of the `Android` protocols throws. Inside `extension Android`, `Error` is this type.
    public enum Error: Swift.Error, Equatable {
        /// adb isn't on this Mac: no Android SDK with platform-tools, and no Homebrew install.
        case adbMissing
        /// The Android SDK has no emulator. Android Studio's SDK Manager installs it.
        case emulatorMissing
        /// No device, AVD, snapshot, app or file with that name. Also for an emulator whose port another one has now: see
        /// `Device.serial`.
        case notFound
        /// adb lists the device, but can't use it: it's offline, or a phone hasn't allowed this Mac. Carries its state.
        case notReady(Device.State)
        /// The method works only on an emulator, and this device is a phone.
        case notAnEmulator
        /// The device doesn't allow root: it's a release build, as images with Google Play are.
        case rootRefused
        /// Android doesn't let adb read or change that path without root.
        case permissionDenied
        /// A path on the device that doesn't start with "/".
        case invalidPath(String)
        /// Android refused an install or an uninstall. Carries Android's code, such as
        /// "INSTALL_FAILED_VERSION_DOWNGRADE".
        case refused(String)
        /// No answer in time: the device may still have done part of it.
        case timedOut
        /// A method added later that this client doesn't implement. Names the method.
        case notSupported(String)
        /// The task was cancelled.
        case cancelled
        /// Anything else: adb's or the emulator's words, and the error underneath when there is one.
        case failed(String, underlying: (any Swift.Error)? = nil)

        /// Words an app can show to people.
        public var message: String {
            switch self {
            case .adbMissing: "adb is not installed"
            case .emulatorMissing: "The Android Emulator is not installed"
            case .notFound: "Not found"
            case .notReady(.unauthorized): "Allow USB debugging on the phone, then try again"
            case .notReady(.offline): "The device is offline"
            case .notReady: "The device is not ready"
            case .notAnEmulator: "This works only on an emulator"
            case .rootRefused: "This device doesn't allow root"
            case .permissionDenied: "Android doesn't allow this without root"
            case .invalidPath(let path): "Not a full path on the device: \(path)"
            case .refused(let code): "Android refused: \(code)"
            case .timedOut: "The device took too long to answer"
            case .notSupported(let method): "\(method) is not supported"
            case .cancelled: "Cancelled"
            case .failed(let message, _): message
            }
        }

        /// Whether nothing works until the person installs the Android tools.
        public var isSetupProblem: Bool { self == .adbMissing || self == .emulatorMissing }

        /// Compares the case and what it carries. `underlying` is left out: errors can't be compared. There is an arm
        /// for each case and no `default`, so a new case can't be forgotten here.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            switch lhs {
            case .adbMissing: if case .adbMissing = rhs { true } else { false }
            case .emulatorMissing: if case .emulatorMissing = rhs { true } else { false }
            case .notFound: if case .notFound = rhs { true } else { false }
            case .notReady(let a): if case .notReady(let b) = rhs { a == b } else { false }
            case .notAnEmulator: if case .notAnEmulator = rhs { true } else { false }
            case .rootRefused: if case .rootRefused = rhs { true } else { false }
            case .permissionDenied: if case .permissionDenied = rhs { true } else { false }
            case .invalidPath(let a): if case .invalidPath(let b) = rhs { a == b } else { false }
            case .refused(let a): if case .refused(let b) = rhs { a == b } else { false }
            case .timedOut: if case .timedOut = rhs { true } else { false }
            case .notSupported(let a): if case .notSupported(let b) = rhs { a == b } else { false }
            case .cancelled: if case .cancelled = rhs { true } else { false }
            case .failed(let a, _): if case .failed(let b, _) = rhs { a == b } else { false }
            }
        }
    }
}
