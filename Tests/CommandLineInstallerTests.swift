import XCTest
@testable import Triage

@MainActor
final class CommandLineInstallerTests: XCTestCase {
    private var dir: String!

    override func setUp() async throws {
        dir = NSTemporaryDirectory() + "triage-cli-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(atPath: dir)
    }

    func testInstallReplaceAndRemove() throws {
        let link = try CommandLineInstaller.install(in: dir)
        XCTAssertEqual(link, dir + "/" + CommandLineInstaller.name)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link), CommandLineInstaller.executable)
        XCTAssertEqual(CommandLineInstaller.status(path: [dir]), .installed(link: link))

        // A link to another copy of Triage counts as one, and installing again replaces it.
        try FileManager.default.removeItem(atPath: link)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "/Volumes/Triage/Triage.app/Contents/MacOS/Triage")
        guard case .otherCopy = CommandLineInstaller.status(path: [dir]) else { return XCTFail("expected otherCopy") }
        _ = try CommandLineInstaller.install(in: dir)
        XCTAssertEqual(CommandLineInstaller.status(path: [dir]), .installed(link: link))

        try CommandLineInstaller.uninstall(link)
        XCTAssertFalse(FileManager.default.fileExists(atPath: link))
    }

    func testLeavesSomeoneElsesCommandAlone() throws {
        let path = dir + "/" + CommandLineInstaller.name
        FileManager.default.createFile(atPath: path, contents: Data("#!/bin/sh\n".utf8))
        XCTAssertThrowsError(try CommandLineInstaller.install(in: dir))
        XCTAssertThrowsError(try CommandLineInstaller.uninstall(path))
        XCTAssertEqual(CommandLineInstaller.status(path: [dir]), .notInstalled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
    }

    func testFoldersOnlyOffersPreferredOnes() {
        let home = NSHomeDirectory()
        let offered = CommandLineInstaller.folders(path: [home + "/.cargo/bin", home + "/.local/bin", "/usr/bin"])
        XCTAssertEqual(offered.map(\.path), [home + "/.local/bin"])
        let none = CommandLineInstaller.folders(path: ["/usr/bin", "/bin"])
        XCTAssertEqual(none, [CommandLineInstaller.Folder(path: home + "/.local/bin", onPath: false)])
    }

    func testShellPathComesBackQuickly() async {
        let started = Date()
        let path = await CommandLineInstaller.shellPath()
        XCTAssertTrue(path.contains("/usr/bin"), "\(path)")
        XCTAssertLessThan(Date().timeIntervalSince(started), 6)
    }

    func testCommandLineModeWhenStartedAsTriage() {
        XCTAssertTrue(CLI.wants(["triage"]))
        XCTAssertTrue(CLI.wants(["/Users/me/.local/bin/triage", "ls"]))
        XCTAssertTrue(CLI.wants(["triage-dev"]))
        XCTAssertTrue(CLI.wants(["/Applications/Triage.app/Contents/MacOS/Triage", "list"]))
        XCTAssertFalse(CLI.wants(["/Applications/Triage.app/Contents/MacOS/Triage"]))
        XCTAssertFalse(CLI.wants(["/Applications/Triage.app/Contents/MacOS/Triage", "-triageWindow"]))
    }

    func testOnlyExactTriageLinksCount() throws {
        let link = dir + "/" + CommandLineInstaller.name
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "/Applications/TriagePro.app/Contents/MacOS/TriagePro")
        XCTAssertEqual(CommandLineInstaller.status(path: [dir]), .notInstalled)
        XCTAssertThrowsError(try CommandLineInstaller.install(in: dir))
    }
}
