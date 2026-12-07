import Foundation
import Testing
@testable import VOFocusKit

struct DeviceSpeechTests {
    private let cut = "Search field Is editing Search for a city or airport Character m"

    @Test func marksSpeechAtTheLimit() throws {
        #expect(cut.count == DeviceSpeech.limit)
        let body = try JSONSerialization.data(withJSONObject: ["heard": ["insertion point at end", cut]])
        let marked = try #require(DeviceSpeech.marking(body))
        let object = try #require(JSONSerialization.jsonObject(with: marked) as? [String: Any])
        let note = try #require(object["speechCutOff"] as? [String: Any])
        #expect(note["speech"] as? [String] == [cut])
        #expect(object["heard"] as? [String] == ["insertion point at end", cut])
    }

    @Test func keepsTheRestByteForByte() throws {
        let body = Data("{\n  \"readyAfter\" : 2.8,\n  \"utterance\" : \"\(cut)\"\n}".utf8)
        let marked = try #require(DeviceSpeech.marking(body))
        let text = try #require(String(data: marked, encoding: .utf8))
        #expect(text.hasPrefix("{\n  \"readyAfter\" : 2.8,\n  \"utterance\" : \"\(cut)\",\n  \"speechCutOff\" : {"))
        #expect((try? JSONSerialization.jsonObject(with: marked)) != nil)
    }

    @Test func findsNestedUtterances() throws {
        let body = try JSONSerialization.data(withJSONObject: ["stops": [["utterance": cut], ["utterance": "One Button"]]])
        #expect(DeviceSpeech.marking(body) != nil)
    }

    @Test func leavesOtherResponsesAlone() throws {
        let short = try JSONSerialization.data(withJSONObject: ["utterance": "Weather"])
        #expect(DeviceSpeech.marking(short) == nil)
        // A 64-character value that isn't speech, such as a label, isn't marked.
        let label = try JSONSerialization.data(withJSONObject: ["value": cut])
        #expect(DeviceSpeech.marking(label) == nil)
        #expect(DeviceSpeech.marking(Data("not json".utf8)) == nil)
    }

    @Test func marksACutOffWalkStop() throws {
        let cut = String(repeating: "a", count: 64)
        let body = Data(#"{"reachedEnd":true,"stops":["\#(cut)","Next"]}"#.utf8)
        let marked = try #require(DeviceSpeech.marking(body))
        #expect(String(decoding: marked, as: UTF8.self).contains("speechCutOff"))
    }
}
