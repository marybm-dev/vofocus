import Foundation
import Testing
@testable import VOFocusKit

@Suite struct AppAllowlistTests {
    @Test func unsetAllowsAnything() {
        #expect(AppAllowlist(nil) == nil)
        #expect(AppAllowlist(" , ") == nil)
    }

    @Test func exactEntriesMatchWholeIDsIgnoringCase() throws {
        let list = try #require(AppAllowlist("com.example.App, com.apple.weather"))
        #expect(list.allows("com.example.app"))
        #expect(list.allows("com.apple.Weather"))
        #expect(!list.allows("com.example.app.extension"))
        #expect(!list.allows("com.apple.MobileSMS"))
    }

    @Test func aPrefixEntryAllowsWhatsUnderIt() throws {
        let list = try #require(AppAllowlist("com.example.*"))
        #expect(list.allows("com.example"))
        #expect(list.allows("com.example.app"))
        #expect(!list.allows("com.examples.app"))
        #expect(!list.allows("com.apple.Preferences"))
        #expect(list.refusal("com.apple.Preferences").contains("VOFOCUS_APPS: com.example.*"))
    }

    @Test func readsTheBundleIDOfABuiltApp() throws {
        let app = FileManager.default.temporaryDirectory.appending(path: "AllowlistTest-\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: app) }
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "com.example.app"], format: .binary, options: 0)
        try plist.write(to: app.appending(path: "Info.plist"))
        #expect(AppAllowlist.bundleId(ofAppAt: app.path) == "com.example.app")
        #expect(AppAllowlist.bundleId(ofAppAt: "/nonexistent.app") == nil)
    }
}
