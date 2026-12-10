import Foundation
import Testing
@testable import VOFocusAudio

@Suite struct CaptionTrackTests {
    let start = Date(timeIntervalSince1970: 1_000)

    @Test func eachCaptionShowsUntilTheNextOrSixSeconds() throws {
        var track = CaptionTrack()
        track.add("Settings, heading", at: start.addingTimeInterval(1))
        track.add("General, button", at: start.addingTimeInterval(2.5))
        let vtt = try #require(track.webVTT(start: start, end: start.addingTimeInterval(30)))
        #expect(vtt == """
            WEBVTT

            00:00:01.000 --> 00:00:02.500
            Settings, heading

            00:00:02.500 --> 00:00:08.500
            General, button

            """)
    }

    @Test func endsWithTheRecording() throws {
        var track = CaptionTrack()
        track.add("Done, button", at: start.addingTimeInterval(9))
        track.add("too late", at: start.addingTimeInterval(11))
        let vtt = try #require(track.webVTT(start: start, end: start.addingTimeInterval(10)))
        #expect(vtt.contains("00:00:09.000 --> 00:00:10.000\nDone, button"))
        #expect(!vtt.contains("too late"))
    }

    @Test func speechBeforeTheVideoStartsAtZero() throws {
        var track = CaptionTrack()
        track.add("Before", at: start.addingTimeInterval(-1))
        #expect(try #require(track.webVTT(start: start, end: start.addingTimeInterval(3))).contains("00:00:00.000 --> 00:00:03.000"))
    }

    @Test func nothingSaidMeansNoFile() {
        var track = CaptionTrack()
        track.add("  ", at: start)
        #expect(track.webVTT(start: start, end: start.addingTimeInterval(5)) == nil)
    }

    @Test func escapesMarkupAndArrows() {
        #expect(CaptionTrack.escape("a <b> & c --> d\ne") == "a &lt;b> &amp; c --&gt; d e")
        #expect(CaptionTrack.timestamp(3725.5) == "01:02:05.500")
    }
}
