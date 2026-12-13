import SwiftUI

/// Five buttons VoiceOver reads the same way ("Star, Button"), each setting a rating.
/// A walk has to keep all five rather than take the repeats for the end of the screen,
/// and activating the one VoiceOver is on has to press that one, not the first.
struct LookAlikeView: View {
    @State private var rating = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Look Alike")
                .font(.title)
                .accessibilityAddTraits(.isHeader)
            Text("Rate the trail")
            HStack(spacing: 16) {
                ForEach(1...5, id: \.self) { star in
                    Button {
                        rating = star
                    } label: {
                        Image(systemName: star <= rating ? "star.fill" : "star")
                            .font(.title)
                    }
                    // The same label for each, as a row of icons often gets.
                    .accessibilityLabel("Star")
                    .accessibilityIdentifier("star\(star)")
                }
            }
            Text("Rating: \(rating) of 5")
                .accessibilityIdentifier("rating")
            Button("Done") {}
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}
