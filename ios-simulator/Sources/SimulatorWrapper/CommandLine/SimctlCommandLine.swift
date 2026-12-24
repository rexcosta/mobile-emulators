import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The client of `Simulator.client(settings:)`: runs the simctl of Xcode.
struct SimctlCommandLine: Simulator.Client {
    var runner: any CommandRunner
    var settings: Simulator.Settings
    /// Where simctl is, or nil without Xcode. Asked each time: Xcode can be installed while the app runs.
    var locateSimctl: @Sendable () -> String?
    /// The app's own process: a recording ends when it's gone.
    var appProcess: pid_t = getpid()

    var isInstalled: Bool { locateSimctl() != nil }

    // MARK: Devices

    func devices() async throws(Simulator.Error) -> [Simulator.Device] {
        try await withSimulatorErrors {
            let list = try await run(["list", "-j"]).stdout
            return try JSONDecoder().decode(DeviceList.self, from: list).models
                .sortedAsInFinder(by: \.runtime.name, \.runtime.identifier, \.name, \.id.uuidString)
        }
    }

    func boot(_ device: Simulator.Device.ID) async throws(Simulator.Error) {
        try await withSimulatorErrors {
            try await withTimeLimit(settings.longTimeout) {
                while try await !tryToBoot(device) { try await Task.sleep(for: .milliseconds(100)) }
            }
        }
        // To simctl, the start has also finished when the device was shut down before its end.
        try await checkBooted(device)
    }

    /// Boots the device, if it isn't booted, and waits until it has finished starting. Gives false if something else, such as
    /// Xcode, booted it in the same moment: simctl calls that an error, and only the next try waits.
    private func tryToBoot(_ device: Simulator.Device.ID) async throws(Simulator.Error) -> Bool {
        do {
            // Not `boot`: on a device that is shutting down, that one says that it is booted, and a wait after it may never
            // end.
            try await run(["bootstatus", device.uuidString, "-b"], timeout: settings.longTimeout)
            return true
        } catch .notBooted {
            return false
        }
    }

    func shutdown(_ device: Simulator.Device.ID) async throws(Simulator.Error) {
        do {
            try await run(["shutdown", device.uuidString], timeout: settings.longTimeout)
        } catch .notBooted {
            // It is shut down already.
        }
    }

    func shutdownAll() async throws(Simulator.Error) {
        try await run(["shutdown", "all"], timeout: settings.longTimeout)
    }

    func reboot(_ device: Simulator.Device.ID) async throws(Simulator.Error) {
        // Not simctl's own `reboot`: it returns before the device has finished starting.
        try await withSimulatorErrors {
            try await withTimeLimit(settings.longTimeout) {
                try await shutdown(device)
                try await boot(device)
            }
        }
    }

    // MARK: The screen

    func screenshot(
        of device: Simulator.Device.ID, screen: Simulator.Screen, to file: URL, format: Simulator.ImageFormat
    ) async throws(Simulator.Error) {
        let display = try await display(screen, of: device, savingTo: file)
        func save(_ type: String, to file: URL) async throws(Simulator.Error) {
            try await run(["io", device.uuidString, "screenshot"] + display + ["--type=\(type)", file.path])
        }
        switch format {
        case .png: try await save("png", to: file)
        case .jpeg: try await save("jpeg", to: file)
        case .tiff: try await save("tiff", to: file)
        case .bmp: try await save("bmp", to: file)
        case .gif:
            // simctl's help lists GIF, but it can't make one.
            try await withPNG(of: device, display) { (png) throws(Simulator.Error) in try Self.saveGIF(of: png, to: file) }
        }
    }

    /// Takes a picture of a screen, gives it to `body`, and deletes it. `display` is simctl's option for the screen.
    func withPNG<T>(
        of device: Simulator.Device.ID, _ display: [String], _ body: (URL) throws(Simulator.Error) -> T
    ) async throws(Simulator.Error) -> T {
        let png = FileManager.default.temporaryDirectory.appending(path: "SimulatorWrapper-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: png) }
        try await run(["io", device.uuidString, "screenshot"] + display + ["--type=png", png.path])
        return try body(png)
    }

    private static func saveGIF(of picture: URL, to file: URL) throws(Simulator.Error) {
        if let source = CGImageSourceCreateWithURL(picture as CFURL, nil),
           let gif = CGImageDestinationCreateWithURL(file as CFURL, UTType.gif.identifier as CFString, 1, nil) {
            CGImageDestinationAddImageFromSource(gif, source, 0, nil)
            if CGImageDestinationFinalize(gif) { return }
        }
        throw .failed("The GIF can't be saved as \(file.path)")
    }

    func startRecording(
        of device: Simulator.Device.ID, screen: Simulator.Screen, to file: URL, codec: Simulator.VideoCodec
    ) async throws(Simulator.Error) -> any Simulator.Recording {
        let display = try await display(screen, of: device, savingTo: file)
        // If the wait throws, the recording is let go, and that stops it.
        let recording = SimctlRecording(of: device, display: display, to: file, codec: codec, simctl: self)
        try await withSimulatorErrors { try await recording.waitUntilItRecords(timeout: settings.timeout) }
        return recording
    }

    /// simctl's option for this screen. Throws if there is no such screen to see, or no folder for the file. simctl would wait
    /// a minute for a picture of a device that is shut down, and record an empty movie of it.
    private func display(
        _ screen: Simulator.Screen, of device: Simulator.Device.ID, savingTo file: URL
    ) async throws(Simulator.Error) -> [String] {
        let folder = file.deletingLastPathComponent().path
        guard FileManager.default.fileExists(atPath: folder) else { throw .failed("There is no folder at \(folder)") }
        guard let display = try await checkBooted(device).display(screen) else { throw .failed("This simulator has no inner screen") }
        return display
    }

    /// The device, if it is booted.
    @discardableResult
    func checkBooted(_ id: Simulator.Device.ID) async throws(Simulator.Error) -> Simulator.Device {
        guard let device = try await devices().first(where: { $0.id == id }) else { throw .deviceNotFound }
        guard device.state == .booted else { throw .notBooted }
        return device
    }

    // MARK: Apps

    func apps(on device: Simulator.Device.ID) async throws(Simulator.Error) -> [Simulator.App] {
        try await withSimulatorErrors {
            let list = try await run(["listapps", device.uuidString]).stdout
            return try Simulator.App.list(simctl: list).sortedAsInFinder(by: \.name, \.bundleID)
        }
    }

    func container(
        _ container: Simulator.Container, ofApp bundleID: String, on device: Simulator.Device.ID
    ) async throws(Simulator.Error) -> URL {
        // All the groups, and not the one: simctl takes a group called "data" for the app's own files, and answers one that
        // the app isn't in with its help.
        let kind = switch container {
        case .bundle: "app"
        case .data: "data"
        case .group: "groups"
        }
        let result = try await simctl(["get_app_container", device.uuidString, bundleID, kind])
        guard result.exitCode != ENOENT else { throw .appNotFound }
        let output = try result.successful().text

        let path = switch container {
        case .bundle, .data: output
        // A line for each group: its identifier, a tab and its folder.
        case .group(let id):
            output.split(whereSeparator: \.isNewline).first { $0.hasPrefix("\(id)\t") }.map { String($0.dropFirst(id.count + 1)) } ?? ""
        }
        // An app without files of its own has the folder "(null)".
        guard path.hasPrefix("/") else { throw .appNotFound }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    // MARK: Running simctl

    /// Runs simctl, and throws its words if it failed.
    @discardableResult
    func run(_ arguments: [String], timeout: TimeInterval? = nil) async throws(Simulator.Error) -> CommandResult {
        try await simctl(arguments, timeout: timeout).successful()
    }

    /// Runs simctl. Without a `timeout`, the command is a quick one.
    private func simctl(_ arguments: [String], timeout: TimeInterval? = nil) async throws(Simulator.Error) -> CommandResult {
        guard let simctl = locateSimctl() else { throw .xcodeMissing }
        return try await withSimulatorErrors {
            try await runner.run(simctl, arguments, timeout: timeout ?? settings.timeout)
        }
    }
}

extension SimctlCommandLine {
    init(settings: Simulator.Settings) {
        self.init(runner: ProcessRunner(), settings: settings) {
            Self.locateSimctl(
                environment: ProcessInfo.processInfo.environment,
                selected: try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link"),
                isExecutable: FileManager.default.isExecutableFile
            )
        }
    }

    /// The simctl of the Xcode in `DEVELOPER_DIR`, else of the one that `xcode-select` chose, else of the one in
    /// Applications. The first two can be the Command Line Tools, which don't have it.
    static func locateSimctl(environment: [String: String], selected: String?, isExecutable: (String) -> Bool) -> String? {
        [environment["DEVELOPER_DIR"], selected, "/Applications/Xcode.app"].compactMap(\.self).filter { !$0.isEmpty }
            // `DEVELOPER_DIR` may also name the app itself.
            .flatMap { ["\($0)/usr/bin/simctl", "\($0)/Contents/Developer/usr/bin/simctl"] }
            .first(where: isExecutable)
    }
}

extension Simulator.Device {
    /// simctl's option for this screen, or nil if the device doesn't have it.
    func display(_ screen: Simulator.Screen) -> [String]? {
        // The only model with two screens of its own: simctl can't choose between them. It finds a single one by itself.
        guard deviceType?.contains("iPhone-Duo") == true else { return screen == .outer ? [] : nil }
        return switch screen {
        case .outer: ["--display=1"]
        case .inner: ["--display=3"]
        }
    }
}

extension Simulator.Error {
    /// What a client throws for an error of the runner, or for a cancelled task.
    init(converting error: any Swift.Error) {
        self = switch error {
        case let error as Simulator.Error: error
        case CommandError.timedOut: .timedOut
        case is CancellationError: .cancelled
        default: .failed(error.localizedDescription, underlying: error)
        }
    }
}

/// Runs `body`, and throws what it throws as a `Simulator.Error`.
func withSimulatorErrors<T>(_ body: () async throws -> T) async throws(Simulator.Error) -> T {
    do {
        return try await body()
    } catch {
        throw Simulator.Error(converting: error)
    }
}

extension Sequence {
    /// Sorts by the first of these names, then by the next one, as the Finder does: "iPhone 9" comes before "iPhone 17".
    func sortedAsInFinder(by names: (KeyPath<Element, String> & Sendable)...) -> [Element] {
        sorted(using: names.map { KeyPathComparator($0, comparator: .localizedStandard) })
    }
}
