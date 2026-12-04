import Foundation
import Testing
@testable import VOFocusKit

@Suite struct UpdateNoticeTests {
    func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "vofocus-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func noticesAReplacedFile() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "vofocus-mcp")
        try Data("one".utf8).write(to: file)
        let watch = UpdateWatch(file)
        #expect(await !watch.shouldTell())
        try Data("version two".utf8).write(to: file)
        #expect(await watch.shouldTell())
        #expect(await !watch.shouldTell())
        #expect(await watch.shouldTell(always: true))
    }

    @Test func noticesALinkToANewVersion() async throws {
        // Homebrew: bin/vofocus-mcp -> Cellar/<version>/bin/vofocus-mcp.
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = FileManager.default
        for version in ["0.1.3", "0.2.0"] {
            try files.createDirectory(at: folder.appending(path: version), withIntermediateDirectories: true)
            try Data("same".utf8).write(to: folder.appending(path: "\(version)/vofocus-mcp"))
        }
        let link = folder.appending(path: "vofocus-mcp")
        try files.createSymbolicLink(at: link, withDestinationURL: folder.appending(path: "0.1.3/vofocus-mcp"))
        let watch = UpdateWatch(link)
        #expect(await !watch.hasChanged())
        try files.removeItem(at: link)
        try files.createSymbolicLink(at: link, withDestinationURL: folder.appending(path: "0.2.0/vofocus-mcp"))
        #expect(await watch.hasChanged())
    }

    @Test func staysQuietWithoutAFile() async {
        let watch = UpdateWatch(URL(filePath: "/nonexistent/vofocus-mcp"))
        #expect(await !watch.hasChanged())
    }
}
