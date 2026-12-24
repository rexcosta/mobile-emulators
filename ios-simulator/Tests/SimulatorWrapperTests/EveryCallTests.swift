import Foundation
import Testing
@testable import SimulatorWrapper

/// What each call does without Xcode, with a cancelled task, and with a device that is gone or shut down.
@Suite struct EveryCallTests {
    // Plain `throws`: before macOS 15, an array can't hold functions with typed throws.
    typealias Call = @Sendable (SimctlCommandLine) async throws -> Void
    private static let device = Fixtures.booted
    private static let file = FileManager.default.temporaryDirectory.appending(path: "SimulatorWrapperTests-none")
    static let calls: [(name: String, run: Call)] = [
        ("devices", { _ = try await $0.devices() }),
        ("boot", { try await $0.boot(device) }),
        ("shutdown", { try await $0.shutdown(device) }),
        ("shutdownAll", { try await $0.shutdownAll() }),
        ("reboot", { try await $0.reboot(device) }),
        ("waitForHomeScreen", { try await $0.waitForHomeScreen(on: device) }),
        ("screenshot", { try await $0.screenshot(of: device, to: file) }),
        ("GIF", { try await $0.screenshot(of: device, to: file, format: .gif) }),
        ("startRecording", { _ = try await $0.startRecording(of: device, to: file) }),
        ("apps", { _ = try await $0.apps(on: device) }),
        ("bundle", { _ = try await $0.container(.bundle, ofApp: "com.example.one", on: device) }),
        ("data", { _ = try await $0.container(.data, ofApp: "com.example.one", on: device) }),
        ("group", { _ = try await $0.container(.group("group.com.example.shared"), ofApp: "com.example.one", on: device) }),
    ]

    @Test(arguments: calls.indices) func withoutXcodeNothingRuns(index: Int) async {
        let (name, call) = Self.calls[index]
        let runner = StubRunner(.ok)
        await #expect(throws: Simulator.Error.xcodeMissing, "\(name)") { try await call(runner.client(simctl: nil)) }
        #expect(runner.calls.isEmpty)
    }

    @Test(arguments: calls.indices) func aCancelledTaskThrowsCancelledAndASlowSimctlTimesOut(index: Int) async {
        let (name, call) = Self.calls[index]
        await #expect(throws: Simulator.Error.cancelled, "\(name)") { try await call(StubRunner { _ in throw CancellationError() }.client()) }
        await #expect(throws: Simulator.Error.timedOut, "\(name)") { try await call(StubRunner { _ in throw CommandError.timedOut }.client()) }
    }

    @Test(arguments: calls.indices) func aDeviceThatIsGoneIsNotFound(index: Int) async {
        let (name, call) = Self.calls[index]
        guard !["devices", "shutdownAll"].contains(name) else { return }  // They ask about no single device.
        // It's gone when simctl lists the devices, or just after that.
        let answers = [#"{ "runtimes" : [], "devices" : {} }"#, Fixtures.list]
        for list in answers {
            let runner = StubRunner { $0.command == .list ? .out(list) : .err(Fixtures.noDevice, exit: 148) }
            await #expect(throws: Simulator.Error.deviceNotFound, "\(name)") { try await call(runner.client()) }
        }
    }

    @Test(arguments: calls.indices) func aDeviceThatIsShutDownIsNotBooted(index: Int) async {
        let (name, call) = Self.calls[index]
        guard !["devices", "boot", "shutdown", "shutdownAll", "reboot"].contains(name) else { return }  // They don't need a booted one.
        let runner = StubRunner { $0.command == .list ? .out(Fixtures.listAfterShutdown) : .err(Fixtures.wrongState, exit: 149) }
        await #expect(throws: Simulator.Error.notBooted, "\(name)") { try await call(runner.client()) }
    }
}
