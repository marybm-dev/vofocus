import SwiftUI

/// A plant-care task row that shows its time before its task, read in logical and in
/// visual order. The good row is a container whose task has the higher
/// `accessibilitySortPriority`, so VoiceOver reads the task first ("Water the ferns",
/// then "8:00 AM"). The bad row has no priorities, so VoiceOver follows the layout and
/// reads the time before the user knows what it's for.
struct PatternsSortView: View {
    var body: some View {
        PatternScreen("Reading Order") {
            HStack {
                Text("8:00 AM")
                    .monospacedDigit()
                    .accessibilitySortPriority(0)
                Text("Water the ferns")
                    .accessibilitySortPriority(1)
            }
            .accessibilityElement(children: .contain)
        } bad: {
            HStack {
                Text("6:00 PM")
                    .monospacedDigit()
                Text("Feed the orchid")
            }
        }
    }
}
