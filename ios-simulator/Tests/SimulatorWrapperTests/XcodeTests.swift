import Foundation
import Testing
@testable import SimulatorWrapper

/// Where simctl is found.
@Suite struct XcodeTests {
    private let xcode = "/Applications/Xcode.app/Contents/Developer/usr/bin/simctl"
    private let beta = "/Applications/Xcode-beta.app/Contents/Developer/usr/bin/simctl"
    private let old = "/Volumes/Old/Xcode.app/Contents/Developer/usr/bin/simctl"

    private func locate(_ developerDir: String? = nil, selected: String? = nil, installed: Set<String>) -> String? {
        SimctlCommandLine.locateSimctl(
            environment: developerDir.map { ["DEVELOPER_DIR": $0] } ?? [:], selected: selected, isExecutable: installed.contains
        )
    }

    @Test func theCommandLineToolsHaveNoSimctlSoXcodeIsFoundWithoutThem() {
        #expect(locate(selected: "/Library/Developer/CommandLineTools", installed: [xcode]) == xcode)
        #expect(locate("/Library/Developer/CommandLineTools", installed: [xcode]) == xcode)
        #expect(locate(installed: [xcode]) == xcode)
    }

    @Test func developerDirWinsThenTheSelectedXcode() {
        let developer = "/Contents/Developer"
        #expect(locate("/Applications/Xcode-beta.app\(developer)", selected: "/Volumes/Old/Xcode.app\(developer)", installed: [xcode, beta, old]) == beta)
        #expect(locate(selected: "/Volumes/Old/Xcode.app\(developer)", installed: [xcode, beta, old]) == old)
        #expect(locate("", selected: "/Volumes/Old/Xcode.app\(developer)", installed: [xcode, old]) == old)
    }

    @Test func developerDirMayNameTheAppItself() {
        #expect(locate("/Applications/Xcode-beta.app", installed: [xcode, beta]) == beta)
    }

    @Test func anEmptyFolderIsNotTheTopOfTheDisk() {
        #expect(locate("", selected: "", installed: ["/usr/bin/simctl"]) == nil)
    }

    @Test func aMacWithoutXcodeHasNone() async {
        #expect(locate(selected: "/Library/Developer/CommandLineTools", installed: []) == nil)
        #expect(!StubRunner(.ok).client(simctl: nil).isInstalled)
        #expect(StubRunner(.ok).client().isInstalled)
    }

    @Test func theClientOfAnAppLooksOnThisMac() {
        let found = SimctlCommandLine.locateSimctl(
            environment: ProcessInfo.processInfo.environment,
            selected: try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link"),
            isExecutable: FileManager.default.isExecutableFile
        )
        #expect(Simulator.client().isInstalled == (found != nil))
    }
}
