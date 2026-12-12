import SwiftUI

/// An icon-only button with and without an accessibility label, in a plant-care app.
/// The good one reads "Log Watering Button"; the bad one has no text at all, so
/// VoiceOver says only "Button".
struct PatternsLabelsView: View {
    var body: some View {
        PatternScreen("Labels") {
            Button {} label: { DropsIcon() }
                .accessibilityLabel("Log Watering")
        } bad: {
            Button {} label: { DropsIcon() }
        }
    }
}

/// Three drops drawn with shapes, so the icon brings no name of its own (an SF Symbol
/// or an asset image could lend the button one).
private struct DropsIcon: View {
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { _ in
                Circle().frame(width: 8, height: 8)
            }
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
}
