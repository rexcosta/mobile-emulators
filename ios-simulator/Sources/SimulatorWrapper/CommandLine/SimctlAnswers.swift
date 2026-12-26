import Foundation

// What simctl prints, and what it means.

extension CommandResult {
    /// The result, or what went wrong: in simctl's words or, for a failure that it doesn't report, in these.
    func successful(otherwise ownWords: String? = nil) throws(Simulator.Error) -> CommandResult {
        let lines = stderr.split(whereSeparator: \.isNewline)
        // The words of most failures come after a line like "An error was encountered processing the command
        // (domain=NSCocoaErrorDomain, code=512):". The exit code alone isn't enough: it is that code cut to a byte, so 512
        // exits with 0.
        let report = lines.firstIndex { $0.hasPrefix("An error was encountered processing the command") }
        guard exitCode != 0 || report != nil else { return self }

        if lines.contains(where: { $0.hasPrefix("Invalid device") }) { throw .deviceNotFound }
        // "Unable to lookup in current state: Shutdown", and the like.
        if let report, lines[report].contains("domain=com.apple.CoreSimulator.SimError, code=405)") { throw .notBooted }

        if let report, let words = lines[(report + 1)...].first { throw .failed(String(words)) }
        let words = ownWords ?? lines.first { !$0.hasPrefix("Note: ") }.map(String.init)
        throw .failed(words ?? "simctl stopped with code \(exitCode)")
    }
}

/// What the client reads of `simctl list -j`.
struct DeviceList: Decodable {
    struct Runtime: Decodable {
        var identifier: String
        var name: String
    }

    struct Device: Decodable {
        var udid: UUID
        var name: String
        var state: String
        var isAvailable: Bool
        var deviceTypeIdentifier: String?
        var dataPath: String
        /// Such as "2026-01-08T23:25:00Z". Text, and not a `Date`: one that can't be read would take the whole list with it.
        var lastUsedAt: String?
    }

    var runtimes: [Runtime]
    /// By the identifier of their runtime, which isn't in `runtimes` when it's no longer installed.
    var devices: [String: [Device]]

    var models: [Simulator.Device] {
        let names = Dictionary(runtimes.map { ($0.identifier, $0.name) }, uniquingKeysWith: { first, _ in first })
        return devices.flatMap { identifier, devices in
            let runtime = names[identifier].map { Simulator.Runtime(identifier: identifier, name: $0) } ?? Simulator.Runtime(identifier: identifier)
            return devices.map {
                Simulator.Device(
                    id: $0.udid, name: $0.name, state: Simulator.Device.State(simctl: $0.state), runtime: runtime,
                    deviceType: $0.deviceTypeIdentifier, isAvailable: $0.isAvailable,
                    dataFolder: URL(filePath: $0.dataPath, directoryHint: .isDirectory),
                    lastStarted: $0.lastUsedAt.flatMap { try? Date($0, strategy: .iso8601) }
                )
            }
        }
    }
}

extension Simulator.Device.State {
    init(simctl state: String) {
        self = switch state {
        case "Shutdown": .shutdown
        case "Booting": .booting
        case "Booted": .booted
        case "Shutting Down": .shuttingDown
        default: .other(state)
        }
    }
}

extension Simulator.Runtime {
    /// An OS that is no longer installed: `com.apple.CoreSimulator.SimRuntime.iOS-18-2` is "iOS 18.2".
    init(identifier: String) {
        let parts = identifier.split(separator: ".").last?.split(separator: "-") ?? []
        // Some OSes are for one model only: `iOS-27-2-iPhone19-4`.
        let version = parts.dropFirst().prefix { $0.allSatisfy(\.isNumber) }.joined(separator: ".")
        let platform = parts.first.map { $0 == "xrOS" ? "visionOS" : String($0) } ?? identifier
        self.init(identifier: identifier, name: version.isEmpty ? platform : "\(platform) \(version)")
    }
}

extension Simulator.App {
    /// The apps of `simctl listapps`: a property list of the old kind, by bundle ID.
    static func list(simctl output: Data) throws -> [Simulator.App] {
        // Not PropertyListDecoder: it can't read this kind's emoji, such as "\Ud83c\Udf89".
        guard let apps = try PropertyListSerialization.propertyList(from: output, format: nil) as? [String: [String: Any]] else {
            throw Simulator.Error.failed("simctl gave no list of apps")
        }
        return apps.map { bundleID, app in
            Simulator.App(
                bundleID: bundleID,
                name: app["CFBundleDisplayName"] as? String ?? bundleID,
                isSystemApp: app["ApplicationType"] as? String != "User",
                dataContainer: (app["DataContainer"] as? String).flatMap { URL(string: $0) },
                groupContainers: (app["GroupContainers"] as? [String: String] ?? [:]).compactMapValues { URL(string: $0) }
            )
        }
    }
}
