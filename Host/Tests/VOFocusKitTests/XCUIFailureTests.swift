import Foundation
import Testing
@testable import VOFocusKit

@Suite struct XCUIFailureTests {
    static let message = """
        Failed to synthesize event: Neither element nor any descendant has keyboard focus. \
        Event dispatch snapshot: Button, identifier: 'save', label: 'Save'
        Element debug description:
        Attributes: Button, 0x1, {{16.0, 304.0}, {370.0, 56.0}}, label: 'Save'
        Path to element:
         →Application, 0x2, pid: 1, label: 'Demo'
        Query chain:
         →Find: Application 'com.example.demo'
        """

    @Test func keepsWhatWentWrong() {
        let brief = RunnerFailure.brief(Self.message)
        #expect(brief.hasPrefix("Failed to synthesize event: Neither element nor any descendant has keyboard focus."))
        #expect(brief.contains("label: 'Save'"))
        #expect(!brief.contains("Path to element"))
        #expect(!brief.contains("Query chain"))
        #expect(brief.hasSuffix("ui_tree shows what's there.)"))
    }

    @Test func leavesShortMessagesAlone() {
        #expect(RunnerFailure.brief("No matches found for \"Save\" Button") == "No matches found for \"Save\" Button")
    }

    @Test func shortensOnlyXCUIFailureResponses() throws {
        let body = try JSONSerialization.data(withJSONObject: ["error": ["code": "xcuiFailure", "message": Self.message]])
        let brief = try #require(RunnerFailure.briefResponse(body))
        let error = try #require((try JSONSerialization.jsonObject(with: brief) as? [String: Any])?["error"] as? [String: Any])
        #expect(error["code"] as? String == "xcuiFailure")
        #expect((error["message"] as? String)?.contains("Query chain") == false)

        let other = try JSONSerialization.data(withJSONObject: ["error": ["code": "notFound", "message": "No element"]])
        #expect(RunnerFailure.briefResponse(other) == nil)
    }
}
