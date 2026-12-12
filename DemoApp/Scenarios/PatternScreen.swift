import SwiftUI

/// The layout every patterns screen shares: a title heading, then a "Good" heading over
/// the accessible version of a pattern and a "Bad" heading over the broken one, in one
/// scrolling column. Each pair differs in one thing, so a walk can tell them apart by
/// what VoiceOver says.
struct PatternScreen<Good: View, Bad: View>: View {
    let title: String
    let good: Good
    let bad: Bad

    init(_ title: String, @ViewBuilder good: () -> Good, @ViewBuilder bad: () -> Bad) {
        self.title = title
        self.good = good()
        self.bad = bad()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(title)
                    .font(.title)
                    .accessibilityAddTraits(.isHeader)
                Text("Good")
                    .font(.title2)
                    .accessibilityAddTraits(.isHeader)
                good
                Text("Bad")
                    .font(.title2)
                    .accessibilityAddTraits(.isHeader)
                bad
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }
}
