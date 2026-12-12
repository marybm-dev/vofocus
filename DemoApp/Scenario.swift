import SwiftUI

/// Each scenario is one focus behavior the tool should be able to verify.
/// Select one at launch with the `-VOScenario <rawValue>` launch argument.
enum Scenario: String, CaseIterable, Identifiable {
    case staticOrder = "static"
    case counter
    case uikitBanner = "uikit-banner"
    case swiftuiError = "swiftui-error"
    case traits
    case longList = "long-list"
    case adjustable
    case containers
    case forecast
    case sections
    case nested
    case alike

    var id: String { rawValue }

    var title: String {
        switch self {
        case .staticOrder: "Static Order"
        case .counter: "Counter"
        case .uikitBanner: "UIKit Banner"
        case .swiftuiError: "SwiftUI Error"
        case .traits: "Traits"
        case .longList: "Long List"
        case .adjustable: "Adjustable"
        case .containers: "Containers"
        case .forecast: "Forecast"
        case .sections: "Sections"
        case .nested: "Nested"
        case .alike: "Speech Alike"
        }
    }

    var summary: String {
        switch self {
        case .staticOrder: "Heading and three buttons in a known order"
        case .counter: "Checks that a tap activates while VoiceOver is on"
        case .uikitBanner: "Save shows a banner and notifies VoiceOver with the API from -VOFocusAPI"
        case .swiftuiError: "Submit moves focus to an error with @AccessibilityFocusState"
        case .traits: "Toggle, hint and long labels, to measure what speech capture includes"
        case .longList: "An off-screen row whose combined label has commas"
        case .adjustable: "A custom adjustable control and a slider (swipe up/down to change)"
        case .containers: "Two cards VoiceOver treats as containers, between a heading and a button"
        case .forecast: "Day rows VoiceOver reads by another label than XCUI's; -VOTip YES covers one with a tip"
        case .sections: "Two headings read alike, a long way to the top, and a row with three custom actions"
        case .nested: "Containers at different depths: sibling cards, a strip, a section holding two lists"
        case .alike: "Neighbors whose speech starts the same way, which a walk must keep apart"
        }
    }

    @MainActor @ViewBuilder
    var view: some View {
        switch self {
        case .staticOrder: StaticOrderView()
        case .counter: CounterView()
        case .uikitBanner: UIKitBannerView()
        case .swiftuiError: SwiftUIErrorView()
        case .traits: TraitsView()
        case .longList: LongListView()
        case .adjustable: AdjustableView()
        case .containers: ContainersView()
        case .forecast: ForecastView()
        case .sections: SectionsView()
        case .nested: NestedContainersView()
        case .alike: AlikeView()
        }
    }

    static func fromLaunchArguments() -> Scenario? {
        // `-VOScenario foo` lands in the UserDefaults argument domain.
        UserDefaults.standard.string(forKey: "VOScenario").flatMap(Scenario.init(rawValue:))
    }
}
