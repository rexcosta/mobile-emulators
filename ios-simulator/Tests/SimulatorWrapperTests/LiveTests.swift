import AVFoundation
import Foundation
import ImageIO
import Testing
@testable import SimulatorWrapper

/// With the simctl of this Mac's Xcode, and only when SIMULATOR_WRAPPER_LIVE is set. Each test makes a device of its own
/// and deletes it: see `withNewDevice`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIMULATOR_WRAPPER_LIVE"] != nil)) struct LiveTests {
    @Test func aDeviceStartsRestartsAndStops() async throws {
        try await withNewDevice { simulators, device, folder in
            func state() async throws -> Simulator.Device.State? { try await simulators.devices().first?.state }
            func lastStarted() async throws -> Date? { try await simulators.devices().first?.lastStarted }

            let new = try await simulators.devices()
            #expect(new.map(\.id) == [device])
            #expect(new[0].name == "New device" && new[0].state == .shutdown && new[0].isAvailable)
            #expect(new[0].runtime.name.hasPrefix("iOS ") && new[0].deviceType != nil)
            #expect(FileManager.default.fileExists(atPath: new[0].dataFolder.path))
            #expect(new[0].lastStarted == nil)

            try await simulators.shutdown(device)
            try await simulators.shutdownAll()
            for (device, error) in [(device, .notBooted), (UUID(), .deviceNotFound)] as [(UUID, Simulator.Error)] {
                await #expect(throws: error) { try await simulators.screenshot(of: device, to: folder.appending(path: "a.png")) }
                await #expect(throws: error) { try await simulators.startRecording(of: device, to: folder.appending(path: "a.mov")) }
                await #expect(throws: error) { try await simulators.waitForHomeScreen(on: device) }
                await #expect(throws: error) { try await simulators.apps(on: device) }
                await #expect(throws: error) { try await simulators.container(.data, ofApp: "com.apple.mobilesafari", on: device) }
            }
            await #expect(throws: Simulator.Error.deviceNotFound) { try await simulators.boot(UUID()) }
            await #expect(throws: Simulator.Error.deviceNotFound) { try await simulators.shutdown(UUID()) }
            await #expect(throws: Simulator.Error.deviceNotFound) { try await simulators.reboot(UUID()) }

            async let first: Void = simulators.boot(device)
            async let second: Void = simulators.boot(device)
            _ = try await (first, second)
            #expect(try await state() == .booted)
            let firstStart = try #require(try await lastStarted())
            #expect(abs(firstStart.timeIntervalSinceNow) < 300)
            try await simulators.boot(device)
            #expect(try await lastStarted() == firstStart, "it ran already")

            try await simulators.reboot(device)
            #expect(try await state() == .booted)
            let secondStart = try #require(try await lastStarted())
            #expect(secondStart > firstStart)
            // Once more for a device that shows it already.
            for _ in 1...2 {
                try await simulators.waitForHomeScreen(on: device)
                try await simulators.screenshot(of: device, to: folder.appending(path: "a.png"))
                #expect(try Self.showsMoreThanTheLogo(Self.image(folder.appending(path: "a.png"))))
            }
            try await simulators.shutdownAll()
            #expect(try await state() == .shutdown)
            #expect(try await lastStarted() == secondStart, "only a start changes it")

            // Shut down before it has finished starting.
            let boot = Task { try await simulators.boot(device) }
            try await eventually("it starts") { try await state() == .booted }
            let wait = Task { try await simulators.waitForHomeScreen(on: device) }
            try await Task.sleep(for: .milliseconds(500))
            try await simulators.shutdown(device)
            await #expect(throws: Simulator.Error.notBooted) { try await boot.value }
            await #expect(throws: Simulator.Error.notBooted) { try await wait.value }
            #expect(try await state() == .shutdown)

            // One that is shut down just boots. A boot that comes during a shutdown waits for that first.
            try await simulators.reboot(device)
            async let shutdown: Void = simulators.shutdown(device)
            try await eventually("it shuts down") { try await state() != .booted }
            try await simulators.boot(device)
            try await shutdown
            #expect(try await state() == .booted)
        }
    }

    @Test func theScreenIsSavedAndRecorded() async throws {
        try await withNewDevice { simulators, device, folder in
            try await simulators.boot(device)
            try await simulators.waitForHomeScreen(on: device)

            let picture = folder.appending(path: "it's 100% ✓ 🎉 #?")
            let types: [Simulator.ImageFormat: String] = [
                .png: "public.png", .jpeg: "public.jpeg", .tiff: "public.tiff", .bmp: "com.microsoft.bmp", .gif: "com.compuserve.gif",
            ]
            for format in Simulator.ImageFormat.allCases {
                try await simulators.screenshot(of: device, to: picture, format: format)
                let source = try #require(CGImageSourceCreateWithURL(picture as CFURL, nil))
                #expect(CGImageSourceGetType(source) as String? == types[format])
                let image = try Self.image(picture)
                #expect(image.width > 500 && image.height > image.width)
                #expect(try Self.showsMoreThanTheLogo(image))
            }

            let movie = folder.appending(path: "it's 100% ✓ 🎉 #?.mov")
            for (codec, type) in [(.hevc, .hevc), (.h264, .h264)] as [(Simulator.VideoCodec, CMFormatDescription.MediaSubType)] {
                let recording = try await simulators.startRecording(of: device, to: movie, codec: codec)
                try await simulators.screenshot(of: device, to: picture)
                try await recording.stop()
                #expect(try await Self.codec(of: movie) == type)
            }

            // Neither can replace a folder.
            await #expect(throws: Simulator.Error.self) { try await simulators.screenshot(of: device, to: folder) }
            await #expect(throws: Simulator.Error.self) { try await simulators.startRecording(of: device, to: folder) }

            // A start that is cancelled, and a recording that nobody keeps, leave the device free for the next one.
            let task = Task { try await simulators.startRecording(of: device, to: folder.appending(path: "cancelled.mov")) }
            try await Task.sleep(for: .milliseconds(130))
            task.cancel()
            await #expect(throws: Simulator.Error.cancelled) { _ = try await task.value }
            _ = try await simulators.startRecording(of: device, to: folder.appending(path: "let go.mov"))
            try await Task.sleep(for: .seconds(1))
            #expect(try await Self.codec(of: folder.appending(path: "let go.mov")) == .hevc)

            let recording = try await simulators.startRecording(of: device, to: movie)
            await #expect(throws: Simulator.Error.self, "one at a time") {
                try await simulators.startRecording(of: device, to: folder.appending(path: "second.mov"))
            }
            try await simulators.shutdown(device)
            await #expect(throws: Simulator.Error.notBooted) { try await recording.stop() }
            #expect(try await Self.codec(of: movie) == .hevc, "what was recorded until then can be played")
        }
    }

    /// The phone stays closed: only Device Hub could open it.
    @Test func aDuoShowsTheScreenThatIsChosen() async throws {
        try await withNewDevice(named: /^iPhone Duo/) { simulators, duo, folder in
            try await simulators.boot(duo)
            let file = folder.appending(path: "a.png")
            func picture(of screen: Simulator.Screen, _ format: Simulator.ImageFormat = .png) async throws -> CGImage {
                try await simulators.screenshot(of: duo, screen: screen, to: file, format: format)
                return try Self.image(file)
            }

            try await simulators.waitForHomeScreen(on: duo)
            #expect(try await Self.showsMoreThanTheLogo(picture(of: .outer)))
            #expect(try await Self.lit(picture(of: .inner)) == 0, "it is off")
            let outer = try await picture(of: .outer), inner = try await picture(of: .inner)
            #expect(outer.width < inner.width && outer.height < inner.height)
            #expect(try await picture(of: .outer, .gif).width == outer.width)
            try await simulators.screenshot(of: duo, to: file)
            #expect(try Self.image(file).width == outer.width, "the one that is on when it starts")

            for (screen, other, picture) in [(.outer, .inner, outer), (.inner, .outer, inner)] as [(Simulator.Screen, Simulator.Screen, CGImage)] {
                let movie = folder.appending(path: "\(screen).mov")
                let recording = try await simulators.startRecording(of: duo, screen: screen, to: movie)
                await #expect(throws: Simulator.Error.self, "one at a time, also of the other screen") {
                    try await simulators.startRecording(of: duo, screen: other, to: folder.appending(path: "second.mov"))
                }
                try await recording.stop()
                #expect(try await Self.codec(of: movie) == .hevc)
                let size = try await AVURLAsset(url: movie).loadTracks(withMediaType: .video).first?.load(.naturalSize)
                #expect(abs((size?.width ?? 0) - CGFloat(picture.width)) < 2, "it shows this screen")
            }
        }
    }

    private static func image(_ file: URL) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    /// The logo is in the middle, so the top fifth is black until the home screen is there. A new one may have only a few icons.
    private static func showsMoreThanTheLogo(_ image: CGImage) throws -> Bool {
        try lit(#require(image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: image.height / 5)))) > 0
    }

    /// How much of it isn't black: 1 is all of it.
    private static func lit(_ image: CGImage) throws -> Double {
        let (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height)
        return try pixels.withUnsafeMutableBytes { pixels in
            let gray = try #require(CGContext(
                data: pixels.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            gray.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return Double(pixels.count { $0 > 0 }) / Double(pixels.count)
        }
    }

    /// How the movie is compressed. Throws if it can't be played.
    private static func codec(of movie: URL) async throws -> CMFormatDescription.MediaSubType? {
        let asset = AVURLAsset(url: movie)
        #expect(try await asset.load(.isPlayable))
        #expect(try await asset.load(.duration).seconds > 0)
        return try await asset.loadTracks(withMediaType: .video).first?.load(.formatDescriptions).first?.mediaSubType
    }

    @Test func theAppsAndTheirFoldersAreFound() async throws {
        try await withNewDevice { simulators, device, folder in
            let name = #"Café “it's” ✓ 🎉 = {a;b} "c" \ d"#
            let bundle = try await Self.makeApp(named: name, group: "group.com.example.shared", in: folder)
            try await simulators.boot(device)
            // Half a minute with four new iPhones at once, and more when the Mac does something else as well.
            _ = try await simulators.runner.run(try #require(simulators.locateSimctl()), ["install", device.uuidString, bundle.path], timeout: 300).successful()

            let apps = try await simulators.apps(on: device)
            let app = try #require(apps.first { $0.bundleID == "com.example.app" })
            #expect(app.name == name && !app.isSystemApp)
            #expect(try await simulators.container(.data, ofApp: app.bundleID, on: device) == app.dataContainer)
            #expect(try await simulators.container(.group("group.com.example.shared"), ofApp: app.bundleID, on: device) == app.groupContainers["group.com.example.shared"])
            #expect(app.groupContainers.count == 1)
            let folders = [app.dataContainer?.appending(path: "Documents"), app.groupContainers.values.first].compactMap(\.self)
            #expect(folders.count == 2 && folders.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
            let installed = try await simulators.container(.bundle, ofApp: app.bundleID, on: device)
            #expect(FileManager.default.fileExists(atPath: installed.appending(path: "Info.plist").path))

            let settings = try #require(apps.first { $0.bundleID == "com.apple.Preferences" })
            #expect(settings.isSystemApp && settings.dataContainer == nil)
            #expect(try await simulators.container(.bundle, ofApp: settings.bundleID, on: device).lastPathComponent == "Preferences.app")
            for (container, id) in [
                (.data, settings.bundleID), (.data, "com.example.none"), (.bundle, "--help"), (.group("group.com.example"), app.bundleID), (.group("data"), app.bundleID),
            ] as [(Simulator.Container, String)] {
                await #expect(throws: Simulator.Error.appNotFound) { try await simulators.container(container, ofApp: id, on: device) }
            }
        }
    }

    /// An app that can be installed, but does nothing.
    private static func makeApp(named name: String, group: String, in folder: URL) async throws -> URL {
        let app = folder.appending(path: "My App.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        func save(_ plist: [String: Any], to file: URL) throws {
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file)
        }
        try save([
            "CFBundleIdentifier": "com.example.app", "CFBundleDisplayName": name, "CFBundleExecutable": "App", "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1", "MinimumOSVersion": "17.0", "UIDeviceFamily": [1],
        ], to: app.appending(path: "Info.plist"))
        let rights = folder.appending(path: "rights.plist")
        try save(["application-identifier": "com.example.app", "com.apple.security.application-groups": [group]], to: rights)
        let source = folder.appending(path: "main.c")
        try Data("int main(void) { return 0; }\n".utf8).write(to: source)
        for arguments in [
            ["--sdk", "iphonesimulator", "clang", "-mios-simulator-version-min=17.0", source.path, "-o", app.appending(path: "App").path]
                + ["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__entitlements", "-Xlinker", rights.path],
            ["codesign", "--sign", "-", app.path],
        ] {
            _ = try await ProcessRunner().run("/usr/bin/xcrun", arguments, timeout: 60).successful()
        }
        return app
    }
}

/// What `simctl list -j` says about the devices that can be made.
private struct Models: Decodable {
    struct Runtime: Decodable {
        struct Model: Decodable { var identifier: String, name: String }
        var identifier: String, name: String, isAvailable: Bool, supportedDeviceTypes: [Model]
    }
    var runtimes: [Runtime]
}

/// Makes an iPhone with the newest iOS of this Mac, in a set of devices of its own, and deletes it after `test`. simctl gets
/// `--set`, and so no command reaches the person's own simulators, not even `shutdownAll`. An iPhone with a number has one
/// screen.
private func withNewDevice(
    named model: Regex<Substring> = /^iPhone \d+/, _ test: (SimctlCommandLine, UUID, URL) async throws -> Void
) async throws {
    let folder = try TemporaryFolder()
    let xcode = try #require(SimctlCommandLine(settings: .defaults).locateSimctl())
    let simctl = try folder.file("simctl", "#!/bin/sh\nexec '\(xcode)' --set '\(folder.url.path)/devices' \"$@\"\n").path
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: simctl)
    try FileManager.default.createDirectory(at: folder.url.appending(path: "devices"), withIntermediateDirectories: true)
    func run(_ arguments: String...) async throws -> CommandResult { try await ProcessRunner().run(simctl, arguments, timeout: 60).successful() }

    let runtimes = try JSONDecoder().decode(Models.self, from: try await run("list", "-j", "runtimes").stdout).runtimes
    let iPhones = runtimes.filter { $0.isAvailable && $0.name.hasPrefix("iOS ") }.flatMap { runtime in
        runtime.supportedDeviceTypes.filter { $0.name.contains(model) }.map { [$0.identifier, runtime.identifier] }
    }
    let iPhone = try #require(iPhones.last, "Xcode has no simulator of this iPhone")
    let device = try #require(UUID(uuidString: try await run("create", "New device", iPhone[0], iPhone[1]).text))

    do {
        try await test(SimctlCommandLine(runner: ProcessRunner(), settings: .defaults, locateSimctl: { simctl }), device, folder.url)
    } catch {
        Issue.record(error)
    }
    _ = try await run("shutdown", "all")
    _ = try await run("delete", "all")
    // simctl leaves the logs of a deleted device behind.
    let logs = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/CoreSimulator/\(device.uuidString)")
    try? FileManager.default.removeItem(at: logs)
}
