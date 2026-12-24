import Foundation
import Testing
@testable import SimulatorWrapper

private let device = Fixtures.booted
private let udid = Fixtures.booted.uuidString

private func folder(_ path: String) -> URL { URL(filePath: "/Users/me/My devices/data/Containers/\(path)", directoryHint: .isDirectory) }

@Suite struct AppsTests {
    @Test func everyAppIsListedByItsName() async throws {
        let runner = StubRunner(.out(Fixtures.apps))
        let apps = try await runner.client().apps(on: device)
        #expect(runner.calls == [.init(arguments: ["listapps", udid], timeout: 4)])
        #expect(apps.map(\.name) == ["Café “it's” ✓ 🎉 = {a;b}", "Café “it's” ✓ 🎉 = {a;b}", "Safari", "Settings"])
        #expect(apps.map(\.id) == ["com.example.one", "com.example.two", "com.apple.mobilesafari", "com.apple.Preferences"])
        #expect(apps.map(\.isSystemApp) == [false, false, true, true])
    }

    @Test func anAppSaysWhereItsFilesAre() async throws {
        let apps = try await StubRunner(.out(Fixtures.apps)).client().apps(on: device)
        #expect(apps[0].dataContainer == folder("Data/Application/99BF8F08-0B5C-4528-9C3B-F67D31A80402"))
        #expect(apps[0].groupContainers == ["group.com.example.shared": folder("Shared/AppGroup/FB7B9B35-A478-4CE6-BDAB-4AD71EF199D8")])
        #expect(apps[2].groupContainers.count == 2)
        #expect(apps[3].dataContainer == nil)
        #expect(apps[3].groupContainers.isEmpty)
    }

    @Test func anAppWithoutANameIsNamedByItsID() async throws {
        let list = CommandResult.out(#"{ "com.example.app" = { ApplicationType = User; }; }"#)
        #expect(try await StubRunner(list).client().apps(on: device).map(\.name) == ["com.example.app"])
    }

    @Test(arguments: ["", "(\n)", "{ a = "]) func anAnswerThatCannotBeReadIsAnError(output: String) async throws {
        let error = await #expect(throws: Simulator.Error.self) { try await StubRunner(.out(output)).client().apps(on: device) }
        guard case .failed = error else { throw try #require(error) }
    }

    @Test func aDeviceWithoutAppsIsNoError() async throws {
        #expect(try await StubRunner(.out("{\n}\n")).client().apps(on: device).isEmpty)
    }
}

@Suite struct ContainerTests {
    private let groups = """
        group.com.example.shared.more\t/Users/me/My devices/data/Containers/Shared/AppGroup/1
        group.com.example.shared\t/Users/me/My devices/data/Containers/Shared/AppGroup/2

        """

    @Test(arguments: [(.bundle, "app"), (.data, "data")] as [(Simulator.Container, String)])
    func theBundleAndTheDataAreFolders(container: Simulator.Container, name: String) async throws {
        let runner = StubRunner(.out("/Users/me/My devices/data/Containers/x\n"))
        #expect(try await runner.client().container(container, ofApp: "com.example.one", on: device) == folder("x"))
        #expect(runner.calls == [.init(arguments: ["get_app_container", udid, "com.example.one", name], timeout: 4)])
    }

    @Test func aGroupIsFoundByItsWholeID() async throws {
        let runner = StubRunner(.out(groups))
        #expect(try await runner.client().container(.group("group.com.example.shared"), ofApp: "com.example.one", on: device) == folder("Shared/AppGroup/2"))
        #expect(runner.commands == [["get_app_container", udid, "com.example.one", "groups"]])
    }

    /// "data" and "groups" are words of simctl, not groups of the app.
    @Test(arguments: ["group.com.example", "data", "groups", "", "/"]) func aGroupTheAppIsNotInIsNotFound(id: String) async {
        await #expect(throws: Simulator.Error.appNotFound) {
            try await StubRunner(.out(groups)).client().container(.group(id), ofApp: "com.example.one", on: device)
        }
    }

    @Test(arguments: [.err(Fixtures.noApp, exit: 2), .out("(null)\n"), .out("")] as [CommandResult])
    func anAppThatIsNotThereOrHasNoSuchFolderIsNotFound(answer: CommandResult) async {
        for container in [.bundle, .data, .group("group.com.example.shared")] as [Simulator.Container] {
            await #expect(throws: Simulator.Error.appNotFound) {
                try await StubRunner(answer).client().container(container, ofApp: "com.example.gone", on: device)
            }
        }
    }
}
