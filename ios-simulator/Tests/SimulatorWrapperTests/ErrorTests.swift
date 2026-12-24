import Foundation
import Testing
@testable import SimulatorWrapper

@Suite struct ErrorTests {
    private static let all: [Simulator.Error] = [
        .xcodeMissing, .deviceNotFound, .notBooted, .appNotFound, .timedOut, .notSupported("a"), .notSupported("b"), .cancelled, .failed("a"),
        .failed("b"),
    ]

    @Test func eachErrorEqualsOnlyItself() {
        for (i, a) in Self.all.enumerated() {
            for (j, b) in Self.all.enumerated() { #expect((a == b) == (i == j), "\(a) and \(b)") }
        }
    }

    @Test func theErrorUnderneathIsNotCompared() {
        #expect(Simulator.Error.failed("x", underlying: CocoaError(.fileNoSuchFile)) == .failed("x"))
    }

    @Test func eachErrorHasWordsForPeople() {
        #expect(Self.all.map(\.message) == [
            "Xcode is not installed", "There is no simulator with this UDID", "The simulator is not booted",
            "The app is not installed on this simulator, or has no such container", "simctl took too long", "a is not supported",
            "b is not supported", "Cancelled", "a", "b",
        ])
    }

    @Test func errorsOfTheRunnerAreConverted() {
        #expect(Simulator.Error(converting: Simulator.Error.notBooted) == .notBooted)
        #expect(Simulator.Error(converting: CancellationError()) == .cancelled)
        #expect(Simulator.Error(converting: CommandError.timedOut) == .timedOut)
        let error = CocoaError(.fileNoSuchFile)
        #expect(Simulator.Error(converting: error) == .failed(error.localizedDescription))
    }
}

@Suite struct SettingsTests {
    @Test func theDefaults() {
        #expect(Simulator.Settings.defaults.timeout == 30)
        #expect(Simulator.Settings.defaults.longTimeout == 300)
        #expect(Simulator.Settings() == .defaults)
    }

    @Test func aTimeUnderOneSecondIsOneSecond() {
        var settings = Simulator.Settings(timeout: 0, longTimeout: .nan)
        #expect([settings.timeout, settings.longTimeout] == [1, 1])
        settings.timeout = -5
        settings.longTimeout = .infinity
        #expect([settings.timeout, settings.longTimeout] == [1, .infinity])
    }
}
