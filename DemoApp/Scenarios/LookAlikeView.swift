import SwiftUI

/// Five buttons VoiceOver reads the same way ("Star, Button"), each setting a rating.
/// A walk has to keep all five rather than take the repeats for the end of the screen,
/// and activating the one VoiceOver is on has to press that one, not the first.
struct LookAlikeView: View {
    @State private var rating = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DemoTitle("Trail Review")
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    DemoIcon(systemName: "figure.hiking", color: .green, size: 44)
                    Text("Rate the trail")
                        .font(.headline)
                }
                HStack(spacing: 14) {
                    ForEach(1...5, id: \.self) { star in
                        Button {
                            rating = star
                        } label: {
                            Image(systemName: star <= rating ? "star.fill" : "star")
                                .font(.title)
                                .foregroundStyle(star <= rating ? Color.yellow : Color.secondary)
                        }
                        // The same label for each, as a row of icons often gets.
                        .accessibilityLabel("Star")
                        .accessibilityIdentifier("star\(star)")
                    }
                }
                Text("Rating: \(rating) of 5")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("rating")
            }
            .demoCard()
            Button("Done") {}
                .buttonStyle(DemoPrimaryButtonStyle())
            Spacer()
        }
        .padding()
        .demoScreen()
    }
}
