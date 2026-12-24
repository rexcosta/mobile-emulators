import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SimulatorWrapper

/// What a screen shows: black, with these parts lit. Each is a share of the width and the height, from the top left.
private struct Picture: Sendable {
    var lit: [CGRect]

    static let black = Picture(lit: [])
    static let logo = Picture(lit: [CGRect(x: 0.41, y: 0.42, width: 0.19, height: 0.11)])
    /// While a new device sets itself up.
    static let logoAndBar = Picture(lit: logo.lit + [CGRect(x: 0.19, y: 0.57, width: 0.62, height: 0.01)])
    /// The time, at the top.
    static let time = Picture(lit: [CGRect(x: 0.13, y: 0.03, width: 0.1, height: 0.02)])
    static let dock = Picture(lit: [CGRect(x: 0.05, y: 0.87, width: 0.9, height: 0.1)])
    static let leftEdge = Picture(lit: [CGRect(x: 0, y: 0.4, width: 0.05, height: 0.1)])
    static let rightEdge = Picture(lit: [CGRect(x: 0.93, y: 0.4, width: 0.05, height: 0.1)])
    static let wallpaper = Picture(lit: [CGRect(x: 0, y: 0, width: 1, height: 1)])

    func save(to file: URL) throws {
        let (width, height) = (200, 400)
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        // Not white: a dock is dark gray on a black wallpaper.
        context.setFillColor(gray: 0.2, alpha: 1)
        for part in lit {
            context.fill(CGRect(
                x: part.minX * Double(width), y: (1 - part.maxY) * Double(height), width: part.width * Double(width),
                height: part.height * Double(height)
            ))
        }
        let png = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(png, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(png))
    }
}

@Suite struct HomeScreenTests {
    private static let device = Fixtures.booted
    private static let hasStarted = ["spawn", device.uuidString, "notifyutil", "-g", "com.apple.springboard.finishedstartup"]

    /// A simctl whose device says in turn whether it has started, and in turn shows these pictures.
    private func starting(_ started: [Bool], showing pictures: [Picture], listing devices: String = Fixtures.list) -> StubRunner {
        let (started, pictures) = (Turns(started), Turns(pictures))
        return simctl(listing: devices) { call in
            guard call.command[0] == "io" else { return .out("com.apple.springboard.finishedstartup \(started.next() ? 71033 : 0)\n") }
            try pictures.next().save(to: URL(filePath: call.command.last!))
            return .ok
        }
    }

    /// What simctl was asked: "list", "spawn" or "io", in short.
    private func questions(_ runner: StubRunner) -> [String] { runner.commands.map { $0[0] } }

    @Test func itWaitsUntilTheDeviceHasStartedAndThenUntilTheLogoIsGone() async throws {
        let runner = starting([false, false, true], showing: [.logo, .black, .dock])
        try await runner.client().waitForHomeScreen(on: Self.device)
        #expect(questions(runner) == ["list", "spawn", "spawn", "spawn", "io", "spawn", "io", "spawn", "io"])
        #expect(runner.calls[1] == .init(arguments: Self.hasStarted, timeout: 4))
        #expect(runner.calls[4].arguments.dropLast() == ["io", Self.device.uuidString, "screenshot", "--type=png"])
        #expect(runner.calls[4].timeout == 4)
        for call in runner.calls where call.command[0] == "io" {
            #expect(!FileManager.default.fileExists(atPath: call.command.last!), "the picture is gone")
        }
    }

    /// While a device starts, only the middle is lit. A home screen has something at an edge.
    @Test(arguments: [
        ("black", .black, true), ("logo", .logo, true), ("logo and bar", .logoAndBar, true), ("time", .time, false), ("dock", .dock, false),
        ("left edge", .leftEdge, false), ("right edge", .rightEdge, false), ("wallpaper", .wallpaper, false),
    ] as [(String, Picture, Bool)])
    fileprivate func aPictureThatIsBlackAtTheEdgesIsNotTheHomeScreen(name: String, picture: Picture, isTheStart: Bool) async throws {
        let runner = starting([true], showing: [picture, .wallpaper])
        let time = try await ContinuousClock().measure { try await runner.client().waitForHomeScreen(on: Self.device) }
        #expect(questions(runner) == ["list", "spawn", "io"] + (isTheStart ? ["spawn", "io"] : []))
        #expect((time > .seconds(1)) == isTheStart, "a new home screen fades in, and one that is there already is ready at once")
    }

    /// The outer one is off while the phone is open.
    @Test func eitherScreenOfADuoCanShowIt() async throws {
        for (pictures, screens) in [([.logo, .black, .dock], ["1", "3", "1"]), ([.logo, .black, .black, .dock], ["1", "3", "1", "3"])] as [([Picture], [String])] {
            let runner = starting([true], showing: pictures, listing: Fixtures.listWithDuo)
            try await runner.client().waitForHomeScreen(on: Fixtures.duo)
            #expect(runner.commands.filter { $0[0] == "io" }.map { $0[3] } == screens.map { "--display=\($0)" })
        }
    }

    /// An app can be black at the edges as well, and a device that is locked is all black.
    @Test func aDeviceThatHasStartedIsNotWaitedForMuchLongerWhateverItShows() async throws {
        let runner = starting([true], showing: [.logo])
        let time = try await ContinuousClock().measure {
            try await runner.client(settings: Simulator.Settings(timeout: 1, longTimeout: 20)).waitForHomeScreen(on: Self.device)
        }
        #expect(time >= .seconds(1) && time < .seconds(10))
    }

    /// Another OS may not say that it has started, or not have the tool that tells.
    @Test(arguments: [CommandResult.out("com.apple.springboard.finishedstartup 0\n"), .err(Fixtures.noTool, exit: 2)])
    func thePictureAloneIsEnoughAfterAWhile(answer: CommandResult) async throws {
        let pictures = Turns([Picture.logo, .wallpaper])
        let runner = simctl { call in
            guard call.command[0] == "io" else { return answer }
            try pictures.next().save(to: URL(filePath: call.command.last!))
            return .ok
        }
        try await runner.client(settings: Simulator.Settings(timeout: 1, longTimeout: 20)).waitForHomeScreen(on: Self.device)
        let questions = questions(runner)
        #expect(questions.suffix(3) == ["io", "spawn", "io"])
        #expect(questions.count { $0 == "io" } == 2 && questions.count > 6, "a picture is slow while the device starts")
    }

    @Test func aStartThatDoesNotEndTimesOut() async {
        await #expect(throws: Simulator.Error.timedOut) {
            try await starting([false], showing: [.logo]).client(settings: Simulator.Settings(longTimeout: 1)).waitForHomeScreen(on: Self.device)
        }
    }

    /// simctl waits a minute for a picture of a device that is shut down, so the picture takes too long. The next question tells why.
    @Test func aDeviceThatIsShutDownMeanwhileIsNotBooted() async {
        let started = Turns([CommandResult.out("com.apple.springboard.finishedstartup 71033\n"), .err(Fixtures.spawnWithoutDevice, exit: 149)])
        let runner = simctl { call in
            guard call.command[0] == "io" else { return started.next() }
            throw CommandError.timedOut
        }
        await #expect(throws: Simulator.Error.notBooted) { try await runner.client().waitForHomeScreen(on: Self.device) }
        #expect(questions(runner) == ["list", "spawn", "io", "spawn"])
    }

    /// It can be slow while a device starts.
    @Test func aPictureThatTakesTooLongIsTakenAgain() async throws {
        let isFirst = Turns([true, false])
        let runner = simctl { call in
            guard call.command[0] == "io" else { return .out("com.apple.springboard.finishedstartup 71033\n") }
            if isFirst.next() { throw CommandError.timedOut }
            try Picture.wallpaper.save(to: URL(filePath: call.command.last!))
            return .ok
        }
        try await runner.client().waitForHomeScreen(on: Self.device)
        #expect(questions(runner) == ["list", "spawn", "io", "spawn", "io"])
    }

    @Test func aPictureThatCannotBeTakenIsAnError() async {
        let runner = simctl { $0.command[0] == "io" ? .err("it broke\n") : .out("com.apple.springboard.finishedstartup 71033\n") }
        await #expect(throws: Simulator.Error.failed("it broke")) { try await runner.client().waitForHomeScreen(on: Self.device) }
    }
}
