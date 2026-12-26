import Foundation
import os

struct ADBScreen: Android.ScreenClient {
    var adb: ADB

    func screenshot(of device: Android.Device) async throws(Android.Error) -> Data {
        try await withAndroidErrors {
            // Not `exec-out`, which has no exit code and mixes Android's warnings into the picture.
            let png = try await adb.shell("screencap -p", on: device).successful().stdout
            guard png.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { throw Android.Error.failed("The device sent no picture") }
            return png
        }
    }

    func startRecording(of device: Android.Device, to file: URL, options: Android.RecordingOptions) async throws(Android.Error) -> any Android.Recording {
        try await withAndroidErrors {
            // Said now: after the recording, it would be too late.
            let folder = file.deletingLastPathComponent().path
            guard FileManager.default.fileExists(atPath: folder) else { throw Android.Error.failed("There is no folder at \(folder)") }

            let sdk = try await adb.shell("getprop ro.build.version.sdk", on: device).successful()
            // If this throws, or its task is cancelled, the recording is let go, and cleans up.
            let recording = ADBRecording(of: device, to: file, arguments: Self.arguments(options, apiLevel: Int(sdk.text) ?? 0), adb: adb)
            try await recording.waitUntilItRecords()
            return recording
        }
    }

    private static func arguments(_ options: Android.RecordingOptions, apiLevel: Int) -> [String] {
        let isUnlimited = (options.timeLimit ?? .infinity) >= .longestTimeLimit
        var seconds = isUnlimited ? 0 : Int(max(1, options.timeLimit ?? 1).rounded(.up))
        // Android 14 takes any time, and 0 for no limit. Before it, 3 minutes is the longest.
        if apiLevel < 34 { seconds = isUnlimited ? 180 : min(seconds, 180) }
        return ["--time-limit", "\(seconds)"] + (options.bitRate.map { ["--bit-rate", "\($0)"] } ?? [])
    }
}

/// A recording that runs on the device, in an `adb shell` that lasts as long as it does. When nobody holds this value any
/// more, the recording ends and its video is deleted from the device.
actor ADBRecording: Android.Recording {
    nonisolated let device: Android.Device
    nonisolated let file: URL
    private let adb: ADB
    /// The video on the device.
    private let video = "/data/local/tmp/AndroidWrapper-\(UUID().uuidString).mp4"
    private let recorder: Task<CommandResult, any Error>
    private let progress = OSAllocatedUnfairLock(initialState: Progress())
    private var wasAskedToStop = false
    private var isSaved = false
    private var stopping: Task<Void, any Error>?

    private struct Progress {
        /// The recorder's process on the device, which it says first.
        var process: Int32?
        var hasEnded = false
    }

    init(of device: Android.Device, to file: URL, arguments: [String], adb: ADB) {
        self.device = device
        self.file = file
        self.adb = adb
        // `exec` gives the recorder the shell's process ID, and Android's signal when adb's connection ends: it completes
        // the video then, too.
        let line = "echo $$ >&2; exec screenrecord \((arguments + [video]).joined(separator: " "))"
        recorder = Task { [progress] in
            defer { progress.withLock { $0.hasEnded = true } }
            return try await adb.runForThisApp(["shell", line], on: device) { line in
                if let process = Int32(line) { progress.withLock { $0.process = $0.process ?? process } }
            }
        }
    }

    deinit {
        guard !isSaved else { return }
        recorder.cancel()
        Task { [recorder, adb, device, video] in
            _ = await recorder.result
            _ = try? await adb.shell("rm -f \(video)", on: device)
        }
    }

    /// Returns when the video has begun, or after about 5 seconds: with the screen off, it begins when that is on.
    func waitUntilItRecords() async throws {
        try await wait { $0.process != nil || $0.hasEnded }
        guard let process = progress.withLock({ $0.process }) else { throw try await failure() }
        for _ in 0..<10 {
            // The recorder makes the file before it's ready, and then writes the start of the video into it.
            let result = try await adb.shell("[ -s \(video) ] && echo recording || kill -0 \(process)", on: device)
            if result.text == "recording" { return }
            guard result.exitCode == 0 else { throw try await failure() }
            try await Task.sleep(for: adb.pollInterval)
        }
    }

    private func wait(until isRight: @escaping @Sendable (Progress) -> Bool) async throws {
        try await withTimeLimit(adb.settings.timeout) { [progress] in
            while !progress.withLock({ isRight($0) }) { try await Task.sleep(for: .milliseconds(20)) }
        }
    }

    /// Why the recorder ended without a video.
    private func failure() async throws -> Android.Error {
        try await wait { $0.hasEnded }
        var result = try await recorder.value
        result.stderr = result.stderr.split(whereSeparator: \.isNewline).filter { Int32($0) == nil }.joined(separator: "\n")
        return .failed(ADB.words(of: result))
    }

    func stop() async throws(Android.Error) {
        do { try await saveOnce() } catch { throw Android.Error(converting: error) }
    }

    /// One at a time: the next one finds the video saved, or tries again.
    private func saveOnce() async throws {
        while let stopping { _ = await stopping.result }
        guard !isSaved else { return }
        let task = Task { try await save() }
        stopping = task
        defer { stopping = nil }
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func save() async throws {
        // Asked once: the second signal would end the recorder before its video is complete. And not after it has ended:
        // another process may have its ID by now.
        if let process = progress.withLock({ $0.hasEnded ? nil : $0.process }), !wasAskedToStop {
            _ = try await adb.shell("kill -INT \(process)", on: device)
            wasAskedToStop = true
        }
        try await wait { $0.hasEnded }

        try await ADBFiles(adb: adb).pull(video, from: device, to: file)
        let size = try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int
        guard size != 0 else {
            try? FileManager.default.removeItem(at: file)
            throw Android.Error.failed("The screen showed nothing to record")
        }
        isSaved = true
        // The video is safe: a copy that stays on the device is no reason to fail.
        _ = try? await adb.shell("rm -f \(video)", on: device)
    }
}

extension ADB {
    /// Runs an adb command without a time limit, and ends it when the app is gone: a recording could go on until the
    /// device is full.
    func runForThisApp(
        _ arguments: [String], on device: Android.Device, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        guard let adb = locateTools().adb else { throw Android.Error.adbMissing }
        try await checkAVD(of: device)
        // The shell becomes adb (`exec`). Next to it, a loop looks every 2 seconds whether the app and adb are there.
        let line = #"(while kill -0 "$0" && kill -0 $$; do sleep 2; done; kill $$) >/dev/null 2>&1 & exec "$@""#
        let command = ["-c", line, "\(appProcess)", adb.path, "-s", device.serial] + arguments
        return try await runner.run("/bin/sh", command, timeout: .infinity, onErrorLine: onErrorLine)
    }
}
