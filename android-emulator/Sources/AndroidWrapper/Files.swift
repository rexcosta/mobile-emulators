import Foundation

extension Android {
    /// A file or a folder on a device.
    public struct FileEntry: Sendable, Hashable, Identifiable {
        public enum Kind: Sendable, Hashable {
            case file
            case folder
            /// A symbolic link.
            case link
            /// A device, a pipe or a socket.
            case other
        }

        public let name: String
        /// The full path, such as "/sdcard/Download/photo.png".
        public let path: String
        public let kind: Kind
        /// In bytes.
        public let size: Int
        public let modified: Date

        public var id: String { path }

        public init(name: String, path: String, kind: Kind, size: Int, modified: Date) {
            self.name = name
            self.path = path
            self.kind = kind
            self.size = size
            self.modified = modified
        }
    }

    /// The files on a device. Paths are full paths, such as "/sdcard/Download": one that doesn't start with "/"
    /// throws `invalidPath`. A path can have any character: the client quotes it for the device's shell.
    ///
    /// Without root, some folders, such as /data and the private folders of apps, throw `permissionDenied`. See
    /// `DevicesClient.enableRoot`.
    public protocol FilesClient: Sendable {
        /// What a folder holds, sorted by name, without "." and "..". Entries that Android hides without root are left out.
        func list(_ path: String, on device: Device) async throws(Error) -> [FileEntry]
        /// The bytes of a file, to show it. For a large file, `pull` is better.
        func read(_ path: String, on device: Device) async throws(Error) -> Data
        /// Copies a file or a folder from the device to `destination` on this Mac: `adb pull`. When `destination` is a
        /// folder that exists, the copy goes inside it.
        func pull(_ path: String, from device: Device, to destination: URL) async throws(Error)
        /// Copies a file or a folder from this Mac to `path` on the device: `adb push`. When `path` is a folder that
        /// exists, the copy goes inside it.
        func push(_ source: URL, to path: String, on device: Device) async throws(Error)
        /// Makes a folder, and the folders above it that are missing.
        func makeFolder(_ path: String, on device: Device) async throws(Error)
        /// Deletes a file, or a folder with everything in it. The device has no trash. Of a link, only the link is
        /// deleted. "/", and a path that ends with "." or "..", can't be deleted.
        func delete(_ path: String, on device: Device) async throws(Error)
    }
}
