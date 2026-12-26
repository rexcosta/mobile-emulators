import Foundation

extension Android {
    /// How `ScreenClient.startRecording` records. Start from `defaults` and change only what you need.
    public struct RecordingOptions: Sendable, Hashable {
        /// The longest the recording may run, in seconds; nil runs it until `Recording.stop()`. Before Android 14,
        /// Android ends every recording after 3 minutes. nil by default.
        public var timeLimit: TimeInterval?
        /// The bit rate of the video, in bits per second (`--bit-rate`); nil keeps Android's own. nil by default.
        public var bitRate: Int?

        public init(timeLimit: TimeInterval? = nil, bitRate: Int? = nil) {
            self.timeLimit = timeLimit
            self.bitRate = bitRate
        }

        /// Until `stop()`, at Android's bit rate.
        public static let defaults = RecordingOptions()
    }

    /// What a device's screen shows. Works on phones too.
    public protocol ScreenClient: Sendable {
        /// A PNG of the screen now: `adb shell screencap -p`.
        func screenshot(of device: Device) async throws(Error) -> Data
        /// Starts recording the screen, and returns once it records: `adb shell screenrecord`. The video, an MP4 without
        /// sound, stays on the device until `Recording.stop()` copies it to `file` on this Mac, in a folder that exists.
        ///
        /// Keep the recording until you stop it: when nothing holds it any more, or the app quits, it ends without a copy.
        /// The video of an app that quit stays on the device until the next recording there, from the same Mac.
        func startRecording(of device: Device, to file: URL, options: RecordingOptions) async throws(Error) -> any Recording
    }

    /// A screen recording that is running, from `ScreenClient.startRecording`.
    public protocol Recording: Sendable {
        var device: Device { get }
        /// Where the video goes on this Mac.
        var file: URL { get }
        /// Stops the recording, copies the video to `file`, and deletes it from the device. A recording that ended at
        /// its time limit is copied all the same. When this throws, the video is still on the device: call it again.
        func stop() async throws(Error)
    }
}
