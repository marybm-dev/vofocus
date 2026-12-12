import SwiftUI

/// A decorative vine drawing, hidden from VoiceOver and exposed. The good half uses
/// `Image(decorative:)`, so a walk goes from the heading straight to the text. The bad
/// half uses `Image(_:)`, which VoiceOver reads by its asset name ("Vine Image"): an
/// extra stop that tells the user nothing.
struct PatternsDecorativeView: View {
    var body: some View {
        PatternScreen("Decorative Images") {
            Image(decorative: "Vine")
                .resizable()
                .scaledToFit()
                .frame(height: 24)
            Text("Your garden is thriving")
        } bad: {
            Image("Vine")
                .resizable()
                .scaledToFit()
                .frame(height: 24)
            Text("Three plants need water")
        }
    }
}
