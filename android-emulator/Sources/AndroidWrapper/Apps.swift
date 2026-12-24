import Foundation

extension Android {
    /// The apps on a device, by package name, such as "com.example.app".
    public protocol AppsClient: Sendable {
        /// The package names, sorted. Android's own apps are left out unless `includingSystem` is true:
        /// `pm list packages`.
        func list(on device: Device, includingSystem: Bool) async throws(Error) -> [String]
        /// Installs an APK, or updates the app and keeps its data: `adb install -r`. When Android refuses, the call
        /// throws `refused` with Android's code, such as "INSTALL_FAILED_VERSION_DOWNGRADE".
        func install(_ apk: URL, on device: Device) async throws(Error)
        /// Removes the app and its data: `adb uninstall`. An app that isn't installed throws `notFound`.
        func uninstall(_ packageName: String, from device: Device) async throws(Error)
        /// Opens the app, as tapping its icon does. Throws `notFound` when the app isn't installed or has no icon.
        func launch(_ packageName: String, on device: Device) async throws(Error)
        /// Stops the app at once, as Force stop in Settings does: `am force-stop`.
        func forceStop(_ packageName: String, on device: Device) async throws(Error)
        /// Deletes the app's data, as if it were just installed: `pm clear`.
        func clearData(of packageName: String, on device: Device) async throws(Error)
        /// Opens a link on the device, such as a deep link into your app. Throws `notFound` when no app opens it.
        func open(_ url: URL, on device: Device) async throws(Error)
    }
}
