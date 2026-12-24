import Foundation
import Testing

/// Collects what a callback gets, from any thread.
final class Received<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Value] = []

    var values: [Value] { lock.withLock { stored } }
    func add(_ value: Value) { lock.withLock { stored.append(value) } }
}

/// Waits until something has happened, and not longer than 10 seconds: a test never hangs.
func eventually(_ what: Comment, _ hasHappened: () async throws -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(10)
    while try await !hasHappened() {
        guard ContinuousClock.now < end else {
            Issue.record(what)
            throw CancellationError()
        }
        try await Task.sleep(for: .milliseconds(2))
    }
}

/// A folder for one test, deleted with this value.
final class TemporaryFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(path: "SimulatorWrapperTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    func file(_ name: String, _ text: String? = nil) throws -> URL {
        let file = url.appending(path: name)
        if let text { try Data(text.utf8).write(to: file) }
        return file
    }
}
