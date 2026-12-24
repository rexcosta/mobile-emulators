import Foundation

struct ADBFiles: Android.FilesClient {
    var adb: ADB

    func list(_ path: String, on device: Android.Device) async throws(Android.Error) -> [Android.FileEntry] {
        try await withAndroidErrors {
            // With a "/" at the end, a link to a folder is opened: /sdcard is one.
            let folder = Self.withoutSlashes(try Self.checked(path)) + "/"
            let line = "find \(ADB.quoted(folder)) -mindepth 1 -maxdepth 1 -exec stat -c '%f %s %Y %n/' {} +"
            let result = try await adb.shell(line, on: device)
            let entries = try Self.entries(in: result.stdout, of: folder)
            // Android hides some entries of a folder that it lists, and says so with an error. The others count.
            if result.exitCode != 0, entries.isEmpty {
                if result.stderr.contains("Not a directory") { throw Android.Error.failed("Not a folder: \(path)") }
                throw Self.error(for: result)
            }
            return entries.sorted { $0.name < $1.name }
        }
    }

    func read(_ path: String, on device: Android.Device) async throws(Android.Error) -> Data {
        try await run("cat \(ADB.quoted(try Self.checked(path)))", on: device, timeout: adb.settings.longTimeout).stdout
    }

    func pull(_ path: String, from device: Android.Device, to destination: URL) async throws(Android.Error) {
        try await copy(["pull", try Self.checked(path), destination.path], device)
    }

    func push(_ source: URL, to path: String, on device: Android.Device) async throws(Android.Error) {
        try await copy(["push", source.path, try Self.checked(path)], device)
    }

    func makeFolder(_ path: String, on device: Android.Device) async throws(Android.Error) {
        _ = try await run("mkdir -p \(ADB.quoted(try Self.checked(path)))", on: device)
    }

    func delete(_ path: String, on device: Android.Device) async throws(Android.Error) {
        // Without the "/" at the end, a link is deleted, and not what is in the folder behind it.
        let target = Self.withoutSlashes(try Self.checked(path))
        guard let last = target.split(separator: "/").last, last != ".", last != ".." else { throw .failed("This can't be deleted: \(path)") }
        // `rm -f` says nothing about a path that isn't there, so `stat` looks first.
        _ = try await run("stat \(ADB.quoted(target)) >/dev/null && rm -rf \(ADB.quoted(target))", on: device, timeout: adb.settings.longTimeout)
    }
}

extension ADBFiles {
    /// Runs a line in the device's shell, and throws when it fails.
    private func run(_ line: String, on device: Android.Device, timeout: TimeInterval? = nil) async throws(Android.Error) -> CommandResult {
        try await withAndroidErrors {
            let result = try await adb.shell(line, on: device, timeout: timeout)
            guard result.exitCode == 0 else { throw Self.error(for: result) }
            return result
        }
    }

    private func copy(_ arguments: [String], _ device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            let result = try await adb.run(arguments, on: device, timeout: adb.settings.longTimeout)
            guard result.exitCode != 0 else { return }
            let words = ADB.words(of: result)
            // The file on this Mac.
            if words.hasPrefix("cannot stat "), words.hasSuffix("No such file or directory") { throw Android.Error.notFound }
            let isAboutTheDevice = ["failed to copy ", "remote object ", "failed to stat remote object "].contains(where: words.hasPrefix)
            throw isAboutTheDevice ? Self.error(for: result) : Android.Error.failed(words)
        }
    }

    /// What a failure on the device means.
    private static func error(for result: CommandResult) -> Android.Error {
        let words = ADB.words(of: result)
        if words.hasSuffix("No such file or directory") || words.hasSuffix("does not exist") { return .notFound }
        if words.hasSuffix("Permission denied") || words.hasSuffix("Operation not permitted") { return .permissionDenied }
        return .failed(words)
    }

    /// A full path, without a NUL: every command would take the path to end there.
    private static func checked(_ path: String) throws(Android.Error) -> String {
        guard path.utf8.first == UInt8(ascii: "/"), !path.utf8.contains(0) else { throw .invalidPath(path) }
        return path
    }

    /// The path without the "/" at its end. "/" itself becomes "".
    private static func withoutSlashes(_ path: String) -> String {
        var path = path
        while path.utf8.last == UInt8(ascii: "/") { path.removeLast() }
        return path
    }

    /// Reads what `stat` printed: "81b0 2048 1766400000 /sdcard/photo.png/", which is the mode in hex, the size, the time
    /// and the path. A name can have every byte but a "/", even a new line, so the "/" after it says where it ends.
    private static func entries(in output: Data, of folder: String) throws -> [Android.FileEntry] {
        let slash = UInt8(ascii: "/")
        let prefix = Array(folder.utf8)
        var entries: [Android.FileEntry] = []
        var rest = [UInt8](output)[...]
        while !rest.isEmpty {
            let fields = rest.split(separator: UInt8(ascii: " "), maxSplits: 3, omittingEmptySubsequences: false)
            guard fields.count == 4, fields[3].starts(with: prefix),
                let mode = UInt32(String(decoding: fields[0], as: UTF8.self), radix: 16),
                let size = UInt64(String(decoding: fields[1], as: UTF8.self)),
                let time = UInt64(String(decoding: fields[2], as: UTF8.self)),
                case let path = fields[3], let end = path.dropFirst(prefix.count).firstIndex(of: slash)
            else { throw Android.Error.failed("The device listed its files in an unknown way") }

            let name = String(decoding: path[(path.startIndex + prefix.count)..<end], as: UTF8.self)
            let kind: Android.FileEntry.Kind = switch mode & 0xF000 {
            case 0x8000: .file
            case 0x4000: .folder
            case 0xA000: .link
            default: .other
            }
            entries.append(Android.FileEntry(
                name: name, path: folder + name, kind: kind, size: Int(clamping: size),
                // A time before 1970 is printed as a very large number.
                modified: Date(timeIntervalSince1970: TimeInterval(Int64(bitPattern: time)))
            ))
            rest = path[(end + 1)...].dropFirst()  // The end of the line.
        }
        return entries
    }
}
