import Foundation
import Testing
@testable import VOFocusKit

@Suite struct DemoTests {
    /// A temporary demo scenarios folder with these files.
    private func makeFolder(_ files: [String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "vofocus-demo-tests-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            FileManager.default.createFile(atPath: folder.appending(path: file).path, contents: Data())
        }
        return folder
    }

    @Test func pathsAreInTheInstallation() {
        let installation = Installation(root: URL(filePath: "/opt/share/vofocus"), buildDirectory: URL(filePath: "/tmp/b"))
        #expect(Demo.scenarios(in: installation).path == "/opt/share/vofocus/scenarios/demo")
        #expect(Demo.buildScript(in: installation).path == "/opt/share/vofocus/scripts/build-demo.sh")
    }

    @Test func namesAreScenarioFilesOnly() throws {
        let folder = try makeFolder(["toggle.yml", "adjustable.yaml", "notes.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(Demo.scenarioNames(in: folder) == ["adjustable", "toggle"])
    }

    @Test func noNamesRunsTheFolder() throws {
        let folder = try makeFolder(["toggle.yml"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try Demo.scenarioPaths([], in: folder) == [folder.path])
    }

    @Test func namesWithOrWithoutExtension() throws {
        let folder = try makeFolder(["toggle.yml", "adjustable.yaml"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let paths = try Demo.scenarioPaths(["toggle", "adjustable.yaml", "toggle.yml"], in: folder)
        #expect(paths == [folder.appending(path: "toggle.yml").path, folder.appending(path: "adjustable.yaml").path,
                          folder.appending(path: "toggle.yml").path])
    }

    @Test func unknownNamesListTheAvailableOnes() throws {
        let folder = try makeFolder(["toggle.yml", "adjustable.yml"])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect {
            try Demo.scenarioPaths(["toggle", "nope", "../toggle"], in: folder)
        } throws: { error in
            guard let error = error as? Demo.UnknownScenarios else { return false }
            return error.names == ["nope", "../toggle"] && error.available == ["adjustable", "toggle"]
                && error.description.contains("adjustable, toggle")
        }
    }

    @Test func buildResultReadsBothLines() {
        let output = "some note\nDEMO_BUNDLE_ID=dev.vofocus.DemoApp\nDEMO_APP=/c/DerivedData/Debug-iphonesimulator/DemoApp.app\n"
        #expect(Demo.buildResult(output) == [
            "DEMO_BUNDLE_ID": "dev.vofocus.DemoApp",
            "DEMO_APP": "/c/DerivedData/Debug-iphonesimulator/DemoApp.app",
        ])
    }

    @Test func buildResultNeedsBoth() {
        #expect(Demo.buildResult("DEMO_BUNDLE_ID=dev.vofocus.DemoApp\n") == nil)
        #expect(Demo.buildResult("DEMO_BUNDLE_ID=dev.vofocus.DemoApp\nDEMO_APP=\n") == nil)
        #expect(Demo.buildResult("") == nil)
    }
}
