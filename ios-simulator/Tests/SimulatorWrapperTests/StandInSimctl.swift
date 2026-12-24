import Foundation
@testable import SimulatorWrapper

/// simctl, and a booted device, as a small shell program in a folder of the test: the real runner starts it.
final class StandInSimctl: Sendable {
    let folder: TemporaryFolder
    private var program: String { folder.url.appending(path: "simctl").path }

    init() throws {
        folder = try TemporaryFolder()
        _ = try folder.file("list", Fixtures.list)
        _ = try folder.file("simctl", "#!/bin/sh\nroot='\(folder.url.path)'\n\(Self.script)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program)
    }

    deinit { if let recorder { kill(recorder, SIGKILL) } }

    func client(appProcess: pid_t = getpid()) -> SimctlCommandLine {
        SimctlCommandLine(
            runner: ProcessRunner(), settings: Simulator.Settings(timeout: 10, longTimeout: 10), locateSimctl: { [program] in program },
            appProcess: appProcess
        )
    }

    /// The process that records; nil when there is none.
    var recorder: pid_t? { (try? text("recorder")).flatMap { pid_t($0.trimmingCharacters(in: .newlines)) } }
    func text(_ name: String) throws -> String { try String(contentsOf: folder.url.appending(path: name), encoding: .utf8) }

    /// The processes that this simctl left behind.
    func processes() async throws -> String {
        try await ProcessRunner().run("/usr/bin/pgrep", ["-fl", folder.url.lastPathComponent], timeout: 10).text
    }

    /// What a recorder writes that got one SIGINT, and could complete its movie.
    static let completeMovie = "start\nsignal\nend\n"

    /// Like the real one, it loses a SIGINT while it starts, and writes the end of the movie after the first one.
    private static let script = #"""
        for file; do :; done
        case "$1 $3" in
        'list '*) cat "$root/list" ;;
        'io screenshot') echo picture > "$file" ;;
        'io recordVideo')
            trap '' INT
            trap 'rm -f "$root/recorder"' EXIT
            echo $$ > "$root/recorder"
            sleep 0.3
            trap 'echo signal >> "$file"; stopped=1' INT
            echo start > "$file"
            echo 'Recording started' >&2
            while [ -z "$stopped" ]; do sleep 0.05; done
            echo 'Recording completed. Writing to disk.' >&2
            sleep 0.3
            # Not the shell's own echo: when nobody reads the message above, that one writes it here.
            /bin/echo end >> "$file"
            echo "Wrote video to: $file" >&2
            exit 0 ;;
        esac
        """#
}
