import Foundation

/// The client of `Android.client(settings:)`: runs adb and the emulator.
struct CommandLineClient: Android.Client {
    var adb: ADB
    /// What the files of an AVD say about it, by its name.
    var avdInfo: @Sendable (String) -> AVDInfo = {
        AVDInfo(name: $0, environment: ProcessInfo.processInfo.environment, home: NSHomeDirectory()) { try? String(contentsOfFile: $0, encoding: .utf8) }
    }
    /// Whether a process still runs, also one that isn't ours.
    var isRunning: @Sendable (pid_t) -> Bool = { kill($0, 0) == 0 || errno == EPERM }

    init(adb: ADB) { self.adb = adb }

    init(settings: Android.Settings) {
        self.init(adb: ADB(runner: ProcessRunner(), settings: settings) {
            Android.Tools.locate(
                environment: ProcessInfo.processInfo.environment, home: NSHomeDirectory(), isExecutable: FileManager.default.isExecutableFile
            )
        })
    }

    var tools: Android.Tools { adb.locateTools() }
    var devices: any Android.DevicesClient { ADBDevices(adb: adb) }
    var emulators: any Android.EmulatorsClient { ADBEmulators(adb: adb, avdInfo: avdInfo, isRunning: isRunning) }
    var screen: any Android.ScreenClient { ADBScreen(adb: adb, isRunning: isRunning) }
    var files: any Android.FilesClient { ADBFiles(adb: adb) }
    var apps: any Android.AppsClient { ADBApps(adb: adb) }
}

extension Android.Tools {
    /// Each tool comes from the first folder that has it: an SDK can lack one of them. Of Android Studio's two folders,
    /// one with both tools goes first: the emulator finds Android only in its own SDK, and an unfinished install has none.
    static func locate(environment: [String: String], home: String, isExecutable: (String) -> Bool) -> Android.Tools {
        let studio = ["\(home)/Library/Android/sdk", "/Library/Android/sdk"]
        let complete = studio.filter { isExecutable("\($0)/platform-tools/adb") && isExecutable("\($0)/emulator/emulator") }
        let sdks = [environment["ANDROID_HOME"], environment["ANDROID_SDK_ROOT"]].compactMap(\.self) + complete + studio
        func first(_ paths: [String]) -> URL? { paths.first(where: isExecutable).map { URL(filePath: $0) } }
        return Android.Tools(
            adb: first(sdks.map { "\($0)/platform-tools/adb" } + ["/opt/homebrew/bin/adb", "/usr/local/bin/adb"]),
            emulator: first(sdks.map { "\($0)/emulator/emulator" })
        )
    }
}

extension Android.Error {
    /// What a client throws for an error of the runner, or for a cancelled task.
    init(converting error: any Swift.Error) {
        self = switch error {
        case let error as Android.Error: error
        case CommandError.timedOut: .timedOut
        case is CancellationError: .cancelled
        default: .failed(error.localizedDescription, underlying: error)
        }
    }
}

/// Runs `body`, and throws what it throws as an `Android.Error`.
func withAndroidErrors<T>(_ body: () async throws -> T) async throws(Android.Error) -> T {
    do {
        return try await body()
    } catch {
        throw Android.Error(converting: error)
    }
}
