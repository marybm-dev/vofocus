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
    case lookAlike = "look-alike"
    case patternsLabels = "patterns-labels"
    case patternsTraits = "patterns-traits"
    case patternsDecorative = "patterns-decorative"
    case patternsGrouping = "patterns-grouping"
    case patternsSort = "patterns-sort"
    case patternsValue = "patterns-value"
    case patternsHint = "patterns-hint"
    case patternsAlert = "patterns-alert"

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
        case .lookAlike: "Look Alike"
        case .patternsLabels: "Patterns: Labels"
        case .patternsTraits: "Patterns: Traits"
        case .patternsDecorative: "Patterns: Garden Art"
        case .patternsGrouping: "Patterns: Grouping"
        case .patternsSort: "Patterns: Task Order"
        case .patternsValue: "Patterns: Values"
        case .patternsHint: "Patterns: Hints"
        case .patternsAlert: "Patterns: Dialogs"
        }
    }

    var summary: String {
        switch self {
        case .staticOrder: "A book's title and three chapters in a known order"
        case .counter: "Checks that a tap activates while VoiceOver is on"
        case .uikitBanner: "Save shows a banner and notifies VoiceOver with the API from -VOFocusAPI"
        case .swiftuiError: "Continue moves focus to an error with @AccessibilityFocusState"
        case .traits: "Toggle, hint and long labels, to measure what speech capture includes"
        case .longList: "An off-screen row whose combined label has commas"
        case .adjustable: "A custom adjustable control and a slider (swipe up/down to change)"
        case .containers: "Two cards VoiceOver treats as containers, between a heading and a button"
        case .forecast: "Day rows VoiceOver reads by another label than XCUI's; -VOTip YES covers one with a tip"
        case .sections: "Two headings read alike, a long way to the top, and a row with three custom actions"
        case .nested: "Containers at different depths: sibling cards, a strip, a section holding two lists"
        case .alike: "Neighbors whose speech starts the same way, which a walk must keep apart"
        case .lookAlike: "Five buttons VoiceOver reads the same way, which a walk and activate must tell apart"
        case .patternsLabels: "An icon-only button with and without an accessibility label"
        case .patternsTraits: "A heading and a button with and without their traits"
        case .patternsDecorative: "A decorative image hidden from VoiceOver and exposed"
        case .patternsGrouping: "A card combined into one element and left as fragments"
        case .patternsSort: "A row read in logical order with sort priority, and in visual order"
        case .patternsValue: "A custom checkbox with and without an accessibility value"
        case .patternsHint: "A button whose result isn't obvious, with and without a hint"
        case .patternsAlert: "A custom dialog that keeps VoiceOver inside it, and one that doesn't"
        }
    }

    /// The menu's icon.
    var symbol: String {
        switch self {
        case .staticOrder: "book.fill"
        case .counter: "cart.fill"
        case .uikitBanner: "person.crop.circle.fill"
        case .swiftuiError: "person.badge.plus"
        case .traits: "switch.2"
        case .longList: "fork.knife"
        case .adjustable: "slider.horizontal.3"
        case .containers: "creditcard.fill"
        case .forecast: "cloud.sun.fill"
        case .sections: "shippingbox.fill"
        case .nested: "square.stack.3d.up.fill"
        case .alike: "ferry.fill"
        case .lookAlike: "star.fill"
        case .patternsLabels: "drop.fill"
        case .patternsTraits: "textformat"
        case .patternsDecorative: "leaf.fill"
        case .patternsGrouping: "bicycle"
        case .patternsSort: "checklist"
        case .patternsValue: "checkmark.square.fill"
        case .patternsHint: "questionmark.bubble.fill"
        case .patternsAlert: "exclamationmark.bubble.fill"
        }
    }

    /// The menu icon's color: behaviors in blue, patterns in green.
    var color: Color {
        rawValue.hasPrefix("patterns") ? .green : .blue
    }

    @MainActor @ViewBuilder
    var view: some View {
        switch self {
        case .staticOrder: StaticOrderView()
        case .counter: CounterView()
        case .uikitBanner: UIKitBannerView().ignoresSafeArea()
        case .swiftuiError: SwiftUIErrorView()
        case .traits: TraitsView()
        case .longList: LongListView()
        case .adjustable: AdjustableView()
        case .containers: ContainersView()
        case .forecast: ForecastView()
        case .sections: SectionsView()
        case .nested: NestedContainersView()
        case .alike: AlikeView()
        case .lookAlike: LookAlikeView()
        case .patternsLabels: PatternsLabelsView()
        case .patternsTraits: PatternsTraitsView()
        case .patternsDecorative: PatternsDecorativeView()
        case .patternsGrouping: PatternsGroupingView()
        case .patternsSort: PatternsSortView()
        case .patternsValue: PatternsValueView()
        case .patternsHint: PatternsHintView()
        case .patternsAlert: PatternsAlertView()
        }
    }

    static func fromLaunchArguments() -> Scenario? {
        // `-VOScenario foo` lands in the UserDefaults argument domain.
        UserDefaults.standard.string(forKey: "VOScenario").flatMap(Scenario.init(rawValue:))
    }
}
