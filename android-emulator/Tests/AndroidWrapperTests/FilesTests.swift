import Foundation
import Testing
@testable import AndroidWrapper

@Suite struct FileListTests {
    /// As Android's stat prints each entry: the mode in hex, the size, the time, and the path with a "/" after it.
    private func list(_ path: String, _ result: CommandResult) async throws -> [Android.FileEntry] {
        try await StubRunner(result).client().files.list(path, on: .emulator)
    }

    @Test func eachKindOfEntryIsRead() async throws {
        let runner = StubRunner(.out("""
            81b0 2048 1766400000 /sdcard/Download/photo.png/
            45f8 4096 1766400060 /sdcard/Download/albums/
            a1ff 21 1766400120 /sdcard/Download/link/
            11b6 0 1766400180 /sdcard/Download/pipe/

            """))
        func entry(_ name: String, _ kind: Android.FileEntry.Kind, _ size: Int, _ time: TimeInterval) -> Android.FileEntry {
            Android.FileEntry(name: name, path: "/sdcard/Download/\(name)", kind: kind, size: size, modified: Date(timeIntervalSince1970: time))
        }
        // By name, whatever order the device has them in.
        #expect(try await runner.client().files.list("/sdcard/Download", on: .emulator) == [
            entry("albums", .folder, 4096, 1_766_400_060), entry("link", .link, 21, 1_766_400_120),
            entry("photo.png", .file, 2048, 1_766_400_000), entry("pipe", .other, 0, 1_766_400_180),
        ])
        // The "/" at the end opens a folder that is a link, as /sdcard is.
        #expect(runner.shellLines == ["find /sdcard/Download/ -mindepth 1 -maxdepth 1 -exec stat -c '%f %s %Y %n/' {} +"])
    }

    @Test func aNameCanHaveAnyCharacter() async throws {
        let names = ["  two  spaces ", "81b0 1 2 fake", "new\nline", "quote'\"", "é ✓ 🎉"].sorted()
        let text = names.map { "81b0 1 1766400000 /sdcard/a b/\($0)/\n" }.joined()
        #expect(try await list("/sdcard/a b/", .out(text)).map(\.name) == names)
        #expect(try await list("/sdcard/a b", .out(text)).map(\.path) == names.map { "/sdcard/a b/\($0)" })
    }

    @Test func aTimeBefore1970IsRead() async throws {
        // Android's stat prints it as a number without a sign.
        #expect(try await list("/sdcard", .out("81b0 0 18446744073709551615 /sdcard/old/\n")).map(\.modified) == [Date(timeIntervalSince1970: -1)])
    }

    @Test func theTopFolderIsListed() async throws {
        let runner = StubRunner(.out("a1ff 21 1766400000 /sdcard/\n41ed 4096 1766400000 /data/\n"))
        #expect(try await runner.client().files.list("/", on: .emulator).map(\.path) == ["/data", "/sdcard"])
        #expect(runner.shellLines.first?.hasPrefix("find / -mindepth 1") == true)
    }

    @Test func anEmptyFolderIsAnEmptyList() async throws {
        #expect(try await list("/sdcard", .ok) == [])
    }

    @Test func anEntryThatAndroidHidesIsLeftOut() async throws {
        let result = CommandResult(exitCode: 1, stdout: Data("41ed 4096 1766400000 /sdcard/\n".utf8), stderr: "stat: '/init': Permission denied\n")
        #expect(try await list("/", result).map(\.name) == ["sdcard"])
    }

    @Test(arguments: [
        ("find: /gone/: No such file or directory\n", .notFound), ("find: /data/: Permission denied\n", .permissionDenied),
        ("find: /sdcard/photo.png/: Not a directory\n", .failed("Not a folder: /gone")), ("find: /x/: I/O error\n", .failed("find: /x/: I/O error")),
    ] as [(String, Android.Error)])
    func aFolderThatCannotBeListedSaysWhy(stderr: String, error: Android.Error) async {
        await #expect(throws: error) { try await list("/gone", .err(stderr)) }
    }
}

@Suite struct FilePathTests {
    @Test(arguments: ["", "sdcard", "~/a", "./a", " /a", "/a\0b"]) func onlyAFullPathIsUsed(path: String) async {
        let runner = StubRunner(.ok)
        let files = runner.client().files
        let here = URL(filePath: "/tmp/a")
        await #expect(throws: Android.Error.invalidPath(path)) { try await files.list(path, on: .emulator) }
        await #expect(throws: Android.Error.invalidPath(path)) { try await files.read(path, on: .emulator) }
        await #expect(throws: Android.Error.invalidPath(path)) { try await files.pull(path, from: .emulator, to: here) }
        await #expect(throws: Android.Error.invalidPath(path)) { try await files.push(here, to: path, on: .emulator) }
        await #expect(throws: Android.Error.invalidPath(path)) { try await files.makeFolder(path, on: .emulator) }
        await #expect(throws: Android.Error.invalidPath(path)) { try await files.delete(path, on: .emulator) }
        #expect(runner.calls.isEmpty)
    }

    @Test(arguments: ["/", "//", "/.", "/sdcard/..", "/sdcard/../", "/sdcard/./"]) func deletingNeverTakesTheTopFolderOrADot(path: String) async {
        let runner = StubRunner(.ok)
        await #expect(throws: Android.Error.failed("This can't be deleted: \(path)")) { try await runner.client().files.delete(path, on: .emulator) }
        #expect(runner.calls.isEmpty)
    }
}

@Suite struct FileCommandTests {
    @Test func readingGivesTheBytes() async throws {
        let bytes = Data([0, 0xFF, 0x0D, 0x0A, 0x80])
        let runner = StubRunner(CommandResult(exitCode: 0, stdout: bytes))
        #expect(try await runner.client().files.read("/sdcard/a b", on: .emulator) == bytes)
        #expect(runner.shellLines == ["cat '/sdcard/a b'"])
        #expect(runner.calls.first?.timeout == 6)
    }

    @Test func copiesGoThroughAdb() async throws {
        let runner = StubRunner(.out("/sdcard/a b: 1 file pulled, 0 skipped. 1.2 MB/s (12 bytes in 0.001s)\n"))
        let files = runner.client().files
        try await files.pull("/sdcard/a b", from: .emulator, to: URL(filePath: "/tmp/it's here.png"))
        try await files.push(URL(filePath: "/tmp/it's here.png"), to: "/sdcard/a b", on: .emulator)
        // adb gets them one by one, so nothing is quoted.
        #expect(runner.commands == [["pull", "/sdcard/a b", "/tmp/it's here.png"], ["push", "/tmp/it's here.png", "/sdcard/a b"]])
        #expect(runner.calls.map(\.timeout) == [6, 6])
    }

    @Test func foldersAreMadeAndPathsDeletedOnTheDevice() async throws {
        let runner = StubRunner(.ok)
        let files = runner.client().files
        try await files.makeFolder("/sdcard/a/b c", on: .emulator)
        try await files.delete("/sdcard/a/b c", on: .emulator)
        try await files.delete("/sdcard/link//", on: .emulator)
        #expect(runner.shellLines == [
            "mkdir -p '/sdcard/a/b c'",
            // rm -f alone says nothing about a file that isn't there.
            "stat '/sdcard/a/b c' >/dev/null && rm -rf '/sdcard/a/b c'",
            // With the "/" at the end, the folder behind a link would be emptied.
            "stat /sdcard/link >/dev/null && rm -rf /sdcard/link",
        ])
    }

    @Test(arguments: [
        ("cat: /x: No such file or directory\n", .notFound), ("cat: /data/x: Permission denied\n", .permissionDenied),
        ("chmod: /x: Operation not permitted\n", .permissionDenied), ("mkdir: '/x': Read-only file system\n", .failed("mkdir: '/x': Read-only file system")),
    ] as [(String, Android.Error)])
    func aCommandThatFailsOnTheDeviceSaysWhy(stderr: String, error: Android.Error) async {
        let files = StubRunner(.err(stderr)).client().files
        await #expect(throws: error) { try await files.read("/x", on: .emulator) }
        await #expect(throws: error) { try await files.makeFolder("/x", on: .emulator) }
        await #expect(throws: error) { try await files.delete("/x", on: .emulator) }
    }

    @Test(arguments: [
        ("adb: error: remote object '/x' does not exist\n", .notFound), ("adb: error: failed to stat remote object '/x': No such file or directory\n", .notFound),
        ("adb: error: failed to stat remote object '/data/x': Permission denied\n", .permissionDenied),
        ("adb: error: failed to copy '/data/x' to '/tmp/x': remote open failed: Permission denied\n", .permissionDenied),
        ("adb: error: failed to copy '/tmp/x' to '/data/x': remote couldn't create file: Permission denied\n", .permissionDenied),
        // About this Mac, not about the device.
        ("adb: error: cannot create '/gone/x': No such file or directory\n", .failed("cannot create '/gone/x': No such file or directory")),
        ("adb: error: cannot create '/System/x': Permission denied\n", .failed("cannot create '/System/x': Permission denied")),
        ("adb: error: cannot stat '/tmp/gone': No such file or directory\n", .notFound),
    ] as [(String, Android.Error)])
    func aCopyThatFailsSaysWhy(stderr: String, error: Android.Error) async {
        let files = StubRunner(.err(stderr)).client().files
        await #expect(throws: error) { try await files.pull("/x", from: .emulator, to: URL(filePath: "/tmp/x")) }
        await #expect(throws: error) { try await files.push(URL(filePath: "/tmp/x"), to: "/x", on: .emulator) }
    }
}
