import Foundation
import Testing
@testable import AndroidWrapper

/// adb, the emulator and a device, as small shell programs in a folder of the test: the real runner starts them, and the
/// device's shell is this Mac's. In that folder, the file "state" is what adb says of the emulator. While there is a file
/// "silent", the emulator doesn't answer. As the real one, it still does later what it was told by then.
final class StandInDevice: Sendable {
    let folder: TemporaryFolder
    /// What stands for /data/local/tmp.
    var temporary: URL { folder.url.appending(path: "tmp") }

    init() throws {
        folder = try TemporaryFolder()
        for name in ["bin", "tmp"] { try FileManager.default.createDirectory(at: folder.url.appending(path: name), withIntermediateDirectories: true) }
        for (name, script) in Self.programs {
            let program = try folder.file(name, "#!/bin/sh\nroot='\(folder.url.path)'\n\(script)\n")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        }
        _ = try folder.file("booted", "1\n")
    }

    func client(settings: Android.Settings = Android.Settings(timeout: 10, bootTimeout: 10, longTimeout: 10), appProcess: pid_t = getpid()) -> CommandLineClient {
        let tools = Android.Tools(adb: folder.url.appending(path: "adb"), emulator: folder.url.appending(path: "emulator"))
        return CommandLineClient(adb: ADB(
            runner: ProcessRunner(), settings: settings, locateTools: { tools }, pollInterval: .milliseconds(20), appProcess: appProcess
        ))
    }

    /// Starts the emulator that `Android.Device.emulator` is.
    func startEmulator() async throws { #expect(try await client().emulators.start("Pixel_9_API_36") == .emulator) }

    func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: folder.url.appending(path: name).path) }
    func text(_ name: String) throws -> String { try String(contentsOf: folder.url.appending(path: name), encoding: .utf8) }
    /// The emulator's process; nil when it doesn't run.
    var emulatorProcess: pid_t? { (try? text("running")).flatMap { pid_t($0.trimmingCharacters(in: .newlines)) } }

    deinit { if let emulatorProcess { kill(emulatorProcess, SIGKILL) } }

    private static let programs = [
        "adb": #"""
            [ "$1" = -s ] && shift 2
            here() { printf '%s' "$1" | sed "s|/data/local/tmp|$root/tmp|g"; }
            case $1 in
            devices)
                echo 'List of devices attached'
                state=$(cat "$root/state" 2>/dev/null || echo device)
                if [ -e "$root/running" ]; then echo "emulator-5554          $state product:p model:sdk_gphone64_arm64 device:d transport_id:1"; fi ;;
            emu)
                [ -e "$root/running" ] || { echo 'error: could not connect to TCP port 5554: Connection refused' >&2; exit 1; }
                [ "$2" = kill ] && touch "$root/kill"
                while [ -e "$root/silent" ]; do sleep 0.05; done
                case "$2 $3" in
                'avd name') cat "$root/name"; echo OK ;;
                'kill ') echo 'OK: killing emulator, bye bye' ;;
                esac ;;
            shell) PATH="$root/bin:$PATH" exec /bin/sh -c "$(here "$2")" ;;
            pull) cp -R "$(here "$2")" "$3" ;;
            push) cp -R "$2" "$(here "$3")" ;;
            esac
            """#,
        "emulator": #"""
            [ "$1" = -list-avds ] && { echo Pixel_9_API_36; echo Medium_Phone; exit; }
            [ "$3" = -fail ] && { echo 'INFO         | starting'; echo 'FATAL        | No space left'; exit 1; }
            printf '%s\0' "$@" > "$root/arguments"
            echo "$2" > "$root/name"
            echo $$ > "$root/running"
            while [ -e "$root/silent" ] || [ ! -e "$root/kill" ]; do sleep 0.05; done
            rm -f "$root/running" "$root/kill"
            """#,
        "bin/getprop": #"""
            case $1 in
            sys.boot_completed) cat "$root/booted" 2>/dev/null ;;
            ro.build.version.sdk) echo 36 ;;
            esac
            """#,
        // Writes the start of its video, and the end when it is told to stop.
        "bin/screenrecord": #"""
            for video; do :; done
            trap 'echo end >> "$video"; exit 0' INT HUP
            echo start > "$video"
            while :; do sleep 0.05; done
            """#,
        // Android's `stat -c` in this Mac's words.
        "bin/stat": #"""
            [ "$1" = -c ] && { shift 2; exec /usr/bin/stat -f '%Xp %z %m %N/' "$@"; }
            exec /usr/bin/stat "$@"
            """#,
    ]
}
