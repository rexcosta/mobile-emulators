import Foundation

/// A recording that runs in a simctl of its own. One SIGINT ends it, and simctl then completes the movie. A second one
/// could spoil the movie. SIGTERM would, and the device would take no more recordings until its next start.
final class SimctlRecording: Simulator.Recording {
    let file: URL
    /// Gets its one SIGINT when it is cancelled.
    private let recorder: Task<CommandResult, any Error>
    /// Ends when the movie is complete, or throws why it isn't.
    private let movie: Task<Void, any Error>
    /// Gives one value when it records, or ends without one.
    private let starts: AsyncStream<Void>

    /// `display` is simctl's option for the screen.
    init(of device: Simulator.Device.ID, display: [String], to file: URL, codec: Simulator.VideoCodec, simctl: SimctlCommandLine) {
        self.file = file
        let (starts, start) = AsyncStream.makeStream(of: Void.self)
        self.starts = starts

        let arguments = ["io", device.uuidString, "recordVideo"] + display + ["--codec=\(codec.simctlName)", "--force", file.path]
        let recorder = Task {
            defer { start.finish() }
            return try await simctl.runForThisApp(arguments) { if $0.hasPrefix("Recording started") { start.yield() } }
        }
        self.recorder = recorder

        // In a task of its own, which nobody cancels. It looks at the movie once: after `stop()`, the app may move it.
        movie = Task {
            do {
                _ = try await recorder.value.successful(otherwise: "The recording ended early")
                try Self.checkMovie(file)
            } catch {
                // simctl doesn't say that the device was shut down, only that it has lost its screen.
                try await simctl.checkBooted(device)
                throw error
            }
        }
    }

    deinit { recorder.cancel() }

    /// Returns when it records. If the task is cancelled, throws once the recording has ended, so the device is free for the
    /// next one. That one waits for the start too: a SIGINT is lost while simctl starts, and the recorder would go on.
    func waitUntilItRecords(timeout: TimeInterval) async throws {
        let hasStarted = try await Task { [starts] in
            try await withTimeLimit(timeout) { await starts.first { _ in true } != nil }
        }.value
        guard hasStarted else {
            try await movie.value
            throw Simulator.Error.failed("The recording ended early")
        }
        if Task.isCancelled {
            try? await stop()
            throw CancellationError()
        }
    }

    func stop() async throws(Simulator.Error) {
        recorder.cancel()
        try await withSimulatorErrors { try await movie.value }
    }

    private static func checkMovie(_ file: URL) throws {
        let size = try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int
        guard size == 0 else { return }
        try? FileManager.default.removeItem(at: file)
        throw Simulator.Error.failed("The screen showed nothing to record")
    }
}

extension SimctlCommandLine {
    /// Runs simctl until its task is cancelled or the app is gone: nobody could end the recording then, and it would go on
    /// until the disk is full.
    func runForThisApp(_ arguments: [String], onErrorLine: @escaping @Sendable (String) -> Void) async throws -> CommandResult {
        guard let simctl = locateSimctl() else { throw Simulator.Error.xcodeMissing }
        // The shell becomes simctl (`exec`). Next to it, a loop looks every 2 seconds whether simctl and the app are there.
        // Nobody reads simctl's messages when the app is gone, and that would kill it (SIGPIPE) before the movie is complete.
        let line = #"trap '' PIPE; (while sleep 2 && kill -0 $$; do kill -0 "$0" || { kill -INT $$; break; }; done) >/dev/null 2>&1 & exec "$@""#
        return try await runner.run(
            "/bin/sh", ["-c", line, "\(appProcess)", simctl] + arguments, timeout: .infinity,
            stop: .interrupt(patience: settings.longTimeout), onErrorLine: onErrorLine
        )
    }
}

extension Simulator.VideoCodec {
    fileprivate var simctlName: String {
        switch self {
        case .hevc: "hevc"
        case .h264: "h264"
        }
    }
}
