import SwiftUI

/// A section title and a control with and without their traits, in a plant-care app.
/// The good half is a title with the header trait and a real Button ("Fern Care
/// Heading", "Mist Fern Button"). The bad half looks the same but is a bold Text and a
/// Text with a tap gesture, so VoiceOver reads only their words: the Headings rotor
/// skips the title and nothing says the text can be pressed.
struct PatternsTraitsView: View {
    var body: some View {
        PatternScreen("Traits") {
            Text("Fern Care")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Button("Mist Fern") {}
        } bad: {
            Text("Cactus Care")
                .font(.headline)
            Text("Repot Cactus")
                .foregroundStyle(.tint)
                .onTapGesture {}
        }
    }
}
