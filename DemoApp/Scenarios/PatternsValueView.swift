import SwiftUI

/// A custom checkbox (a button drawn to look like a toggle) with and without an
/// accessibility value, in a plant-care app's settings. Both start checked. The good
/// one says its state ("Frost Guard, On, Button"); the bad one shows it only as a
/// drawing, so VoiceOver reads "Rain Skip Button" and the user can't tell whether it's
/// on.
struct PatternsValueView: View {
    @State private var frostGuard = true
    @State private var rainSkip = true

    var body: some View {
        PatternScreen("Values") {
            Checkbox(title: "Frost Guard", isOn: $frostGuard)
                .accessibilityValue(frostGuard ? "On" : "Off")
        } bad: {
            Checkbox(title: "Rain Skip", isOn: $rainSkip)
        }
    }
}

private struct Checkbox: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(lineWidth: 2))
                    .frame(width: 24, height: 24)
                Text(title)
            }
        }
    }
}
