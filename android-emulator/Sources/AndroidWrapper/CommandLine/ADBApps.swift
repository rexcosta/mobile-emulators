import Foundation

struct ADBApps: Android.AppsClient {
    var adb: ADB

    func list(on device: Android.Device, includingSystem: Bool) async throws(Android.Error) -> [String] {
        try await withAndroidErrors {
            let result = try await adb.shell(includingSystem ? "pm list packages" : "pm list packages -3", on: device).successful()
            return result.text.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("package:") }.map { String($0.dropFirst("package:".count)) }.sorted()
        }
    }

    func install(_ apk: URL, on device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            let result = try await adb.run(["install", "-r", apk.path], on: device, timeout: adb.settings.longTimeout)
            // An older adb exits with 0 all the same.
            if let refusal = Self.refusal(in: result) { throw refusal }
            guard result.exitCode != 0 else { return }
            let words = ADB.words(of: result)
            // The file on this Mac.
            if words.hasPrefix("failed to stat "), words.hasSuffix("No such file or directory") { throw Android.Error.notFound }
            throw Android.Error.failed(words)
        }
    }

    func uninstall(_ packageName: String, from device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            let app = try Self.checked(packageName)
            let result = try await adb.run(["uninstall", app], on: device, timeout: adb.settings.longTimeout)
            let refusal = Self.refusal(in: result)
            guard result.exitCode != 0 || refusal != nil else { return }
            guard try await isInstalled(app, on: device) else { throw Android.Error.notFound }
            throw refusal ?? .failed(ADB.words(of: result))
        }
    }

    func launch(_ packageName: String, on device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            // One line for each icon of the app, such as "com.example.app/.MainActivity".
            let icons = try await adb.shell("cmd package query-activities --components \(try Self.checked(packageName))", on: device).successful()
            guard let icon = icons.text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("\(packageName)/") }) else { throw Android.Error.notFound }
            // As the home screen does it: the flags bring an app that runs already to the front as it was.
            try await start("-a android.intent.action.MAIN -c android.intent.category.LAUNCHER -f 0x10200000 -n \(ADB.quoted(String(icon)))", on: device)
        }
    }

    func forceStop(_ packageName: String, on device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            // `am` says nothing about an app that isn't there.
            guard try await isInstalled(try Self.checked(packageName), on: device) else { throw Android.Error.notFound }
            _ = try await adb.shell("am force-stop \(packageName)", on: device).successful()
        }
    }

    func clearData(of packageName: String, on device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors {
            let result = try await adb.shell("pm clear \(try Self.checked(packageName))", on: device)
            guard result.exitCode != 0 else { return }
            guard try await isInstalled(packageName, on: device) else { throw Android.Error.notFound }
            throw Android.Error.failed(ADB.words(of: result))
        }
    }

    func open(_ url: URL, on device: Android.Device) async throws(Android.Error) {
        try await withAndroidErrors { try await start("-a android.intent.action.VIEW -d \(ADB.quoted(url.absoluteString))", on: device) }
    }
}

extension ADBApps {
    /// Runs `am start`, which exits with 0 even when nothing opened: a line that starts with "Error:" says so.
    private func start(_ arguments: String, on device: Android.Device) async throws {
        let result = try await adb.shell("am start \(arguments)", on: device)
        if let line = result.stderr.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("Error: ") }) {
            throw line.contains("unable to resolve Intent") ? Android.Error.notFound : .failed(String(line.dropFirst("Error: ".count)))
        }
        _ = try result.successful()
    }

    private func isInstalled(_ app: String, on device: Android.Device) async throws -> Bool {
        let result = try await adb.shell("pm path \(app)", on: device)
        if result.text.hasPrefix("package:") { return true }
        // Silent when the app is missing. While Android starts, there is nobody to ask.
        guard result.stderr.isEmpty else { throw Android.Error.failed(ADB.words(of: result)) }
        return false
    }

    /// Android's code in "Failure [INSTALL_FAILED_VERSION_DOWNGRADE: Downgrade detected: …]".
    private static func refusal(in result: CommandResult) -> Android.Error? {
        let text = result.stderr + result.text
        guard let start = text.firstRange(of: "Failure [") else { return nil }
        return .refused(String(text[start.upperBound...].prefix { !":] ".contains($0) }))
    }

    /// A package name has letters, digits, "_" and ".". No app has another one, and it would be more than a word for the
    /// device's shell.
    private static func checked(_ packageName: String) throws -> String {
        guard packageName.isMade(of: "._") else { throw Android.Error.notFound }
        return packageName
    }
}
