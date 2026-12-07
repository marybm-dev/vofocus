import Foundation
import Testing
@testable import VOFocusKit

@Suite struct TreeFormatterTests {
    @Test func dropsUnlabeledContainersAndKeepsTheirChildren() throws {
        let json = """
        {"type":"application","label":"Demo","frame":[0,0,402,874],"children":[
          {"type":"window","frame":[0,0,402,874],"children":[
            {"type":"other","frame":[0,0,402,874],"children":[
              {"type":"staticText","label":"Sign Up","frame":[16,78,96,41.66]},
              {"type":"textField","frame":[16,135.6,370,34]},
              {"type":"button","identifier":"submit","label":"Submit","frame":[16,185.6,54,24.3]}
            ]}
          ]}
        ]}
        """
        let outline = try TreeFormatter.outline(fromJSON: Data(json.utf8))
        #expect(outline == """
        application "Demo" [0,0,402,874]
          staticText "Sign Up" [16,78,96,42]
          textField [16,136,370,34]
          button "Submit" #submit [16,186,54,24]
        """)
    }

    @Test func keepsContainersThatHaveAnIdentifier() throws {
        let json = """
        {"type":"other","identifier":"card","frame":[0,0,10,10],"children":[
          {"type":"button","label":"OK","frame":[1,1,5,5]}
        ]}
        """
        let outline = try TreeFormatter.outline(fromJSON: Data(json.utf8))
        #expect(outline == "other #card [0,0,10,10]\n  button \"OK\" [1,1,5,5]")
    }

    static let forecast = Data("""
        {"type":"application","label":"Forecast","frame":[0,0,402,874],"children":[
          {"type":"window","frame":[0,0,402,874],"children":[
            {"type":"other","label":"Hourly Forecast","frame":[0,100,402,120],"children":[
              {"type":"button","label":"Now, 52°","frame":[0,100,60,120]},
              {"type":"button","label":"1PM, 54°","frame":[60,100,60,120]}
            ]},
            {"type":"other","label":"Daily Forecast","frame":[0,240,402,300],"children":[
              {"type":"button","label":"Today, 41°, 59°","frame":[0,240,402,44]},
              {"type":"button","label":"Sun, 35°, 55°","frame":[0,284,402,44]}
            ]},
            {"type":"image","label":"Search","frame":[20,500,25,24]},
            {"type":"other","label":"Search","frame":[0,490,402,80],"children":[
              {"type":"searchField","label":"Search","value":"Springfield","frame":[16,500,370,36]}
            ]},
            {"type":"toolbar","label":"Above Keyboard","frame":[0,560,402,40]},
            {"type":"other","identifier":"inputView","frame":[0,580,402,294]}
          ]},
          {"type":"window","frame":[0,0,402,874],"children":[
            {"type":"other","frame":[0,580,402,294],"children":[
              {"type":"other","frame":[0,600,402,216],"children":[
                {"type":"keyboard","frame":[0,600,402,216],"children":[
                  {"type":"key","label":"q","frame":[0,610,40,40]}
                ]}
              ]},
              {"type":"other","frame":[0,600,402,274],"children":[
                {"type":"button","label":"Next keyboard","frame":[8,810,68,60]},
                {"type":"button","label":"Dictate","identifier":"dictation","frame":[316,810,68,60]}
              ]}
            ]}
          ]}
        ]}
        """.utf8)

    @Test func leavesOutTheKeyboardUnlessAsked() throws {
        let outline = try TreeFormatter.outline(fromJSON: Self.forecast)
        #expect(!outline.contains("key \"q\""))
        #expect(!outline.contains("Next keyboard") && !outline.contains("Dictate") && !outline.contains("inputView"))
        #expect(outline.contains("toolbar \"Above Keyboard\""))
        #expect(outline.hasSuffix("(The on-screen keyboard is left out; pass keyboard: true to see its keys.)"))
        let withKeys = try TreeFormatter.outline(fromJSON: Self.forecast, filter: .init(keyboard: true))
        #expect(withKeys.contains("key \"q\"") && withKeys.contains("Dictate"))
        #expect(!withKeys.contains("left out"))
    }

    @Test func showsOneSection() throws {
        let outline = try TreeFormatter.outline(fromJSON: Self.forecast, filter: .init(within: "daily forecast"))
        #expect(outline == """
        other "Daily Forecast" [0,240,402,300]
          button "Today, 41°, 59°" [0,240,402,44]
          button "Sun, 35°, 55°" [0,284,402,44]
        """)
    }

    @Test func keepsMatchesWithWhatsAroundThem() throws {
        let outline = try TreeFormatter.outline(fromJSON: Self.forecast, filter: .init(contains: "35°"))
        #expect(outline == """
        application "Forecast" [0,0,402,874]
          other "Daily Forecast" [0,240,402,300]
            button "Sun, 35°, 55°" [0,284,402,44]
        (The on-screen keyboard is left out; pass keyboard: true to see its keys.)
        """)
        let byValue = try TreeFormatter.outline(fromJSON: Self.forecast, filter: .init(contains: "springfield", type: "searchField"))
        #expect(byValue.contains("searchField \"Search\" = Springfield"))
        #expect(!byValue.contains("button"))
    }

    @Test func filtersByTypeWithinASection() throws {
        let outline = try TreeFormatter.outline(fromJSON: Self.forecast, filter: .init(within: "Hourly Forecast", type: "Button"))
        #expect(outline == """
        other "Hourly Forecast" [0,100,402,120]
          button "Now, 52°" [0,100,60,120]
          button "1PM, 54°" [60,100,60,120]
        """)
    }

    @Test func withinPrefersASectionToAnIconOfTheSameName() throws {
        let outline = try TreeFormatter.outline(fromJSON: Self.forecast, filter: .init(within: "search"))
        #expect(outline == """
        other "Search" [0,490,402,80]
          searchField "Search" = Springfield [16,500,370,36]
        """)
    }

    @Test func saysWhenNothingMatches() throws {
        let missing = try TreeFormatter.outline(fromJSON: Self.forecast, filter: .init(within: "Radar"))
        #expect(missing.hasPrefix("No element is labeled or identified \"Radar\""))
        let none = try TreeFormatter.outline(fromJSON: Self.forecast, filter: .init(contains: "snow", type: "cell"))
        #expect(none.hasPrefix("No element of type cell containing \"snow\"."))
    }

    @Test func dropsTextThatOnlyRepeatsItsElementsLabel() throws {
        let json = """
        {"type":"other","label":"Save","frame":[0,0,10,10],"children":[
          {"type":"staticText","label":"Save","frame":[0,0,10,10]},
          {"type":"staticText","label":"Saves your work","frame":[0,0,10,10]}
        ]}
        """
        let outline = try TreeFormatter.outline(fromJSON: Data(json.utf8))
        #expect(outline == "other \"Save\" [0,0,10,10]\n  staticText \"Saves your work\" [0,0,10,10]")
    }

    @Test func shortensLongRunsUnlessFiltered() throws {
        let bars = (0..<60).map { #"{"type":"image","label":"Minute \#($0)","frame":[0,0,1,1]}"# }
        let json = #"{"type":"other","label":"Rain","frame":[0,0,60,10],"children":["#
            + bars.joined(separator: ",") + #",{"type":"button","label":"Done","frame":[0,0,5,5]}]}"#
        let outline = try TreeFormatter.outline(fromJSON: Data(json.utf8))
        #expect(outline.contains("Minute 9\""))
        #expect(!outline.contains("Minute 10\""))
        #expect(outline.contains("  … 50 more image (ui_tree with within, contains or type shows them all)"))
        #expect(outline.hasSuffix("button \"Done\" [0,0,5,5]"))
        let all = try TreeFormatter.outline(fromJSON: Data(json.utf8), filter: .init(within: "Rain"))
        #expect(all.contains("Minute 59\"") && !all.contains("more image"))
        // Off-screen elements stay: they show where things are without scrolling.
        let short = (0..<30).map { #"{"type":"cell","label":"Row \#($0)","frame":[0,\#($0 * 900),10,10]}"# }
        let list = try TreeFormatter.outline(fromJSON: Data((#"{"type":"table","label":"List","frame":[0,0,10,10],"children":["#
            + short.joined(separator: ",") + "]}").utf8))
        #expect(list.contains("Row 29\""))
    }

    static let rows = Data("""
        {"type":"application","label":"Forecast","frame":[0,0,400,800],"children":[
          {"type":"other","label":"10-Day Forecast","frame":[0,0,400,400],"children":[
            {"type":"button","label":"Saturday, Drizzle, 40%, low 32°, high 49°","frame":[0,0,400,40],"children":[
              {"type":"staticText","label":"Sat","frame":[0,0,40,40]},
              {"type":"image","label":"Drizzle","frame":[40,0,40,40]},
              {"type":"other","label":"H:49° L:32°","frame":[80,0,80,40],"children":[
                {"type":"staticText","label":"H:49° L:32°","frame":[80,0,80,40]}
              ]},
              {"type":"button","label":"Details","identifier":"details","frame":[300,0,40,40]},
              {"type":"button","frame":[0,0,400,40],"children":[
                {"type":"image","identifier":"cloud.drizzle.fill","frame":[40,0,40,40]}
              ]}
            ]}
          ]},
          {"type":"other","label":"Air Quality","frame":[0,400,400,100],"children":[
            {"type":"staticText","label":"42","frame":[0,400,40,40]},
            {"type":"staticText","label":"Good","frame":[40,400,40,40]}
          ]}
        ]}
        """.utf8)

    @Test func foldsTheTextInsideARowVoiceOverReadsAsOne() throws {
        let outline = try TreeFormatter.outline(fromJSON: Self.rows, filter: .init(within: "10-Day Forecast"))
        #expect(outline == """
        other "10-Day Forecast" [0,0,400,400]
          button "Saturday, Drizzle, 40%, low 32°, high 49°" [0,0,400,40]
            button "Details" #details [300,0,40,40]
        """)
        // Searching still finds the text inside.
        let found = try TreeFormatter.outline(fromJSON: Self.rows, filter: .init(contains: "H:49"))
        #expect(found.contains("\"H:49° L:32°\""))
    }

    @Test func depthGivesATableOfContents() throws {
        let outline = try TreeFormatter.outline(fromJSON: Self.rows, filter: .init(depth: 2))
        #expect(outline == """
        application "Forecast" [0,0,400,800]
          other "10-Day Forecast" [0,0,400,400] (2 more inside)
          other "Air Quality" [0,400,400,100] (2 more inside)
        """)
    }

    @Test func depthNamesWhatsInAnUnlabeledRow() throws {
        let json = """
        {"type":"collectionView","identifier":"list","frame":[0,0,400,800],"children":[
          {"type":"cell","frame":[0,0,400,50],"children":[
            {"type":"image","frame":[0,0,20,20]},
            {"type":"staticText","label":"General","frame":[30,0,100,20]}
          ]}
        ]}
        """
        let outline = try TreeFormatter.outline(fromJSON: Data(json.utf8), filter: .init(depth: 2))
        #expect(outline.hasSuffix("cell [0,0,400,50] (2 more inside: \"General\"…)"))
    }
}
