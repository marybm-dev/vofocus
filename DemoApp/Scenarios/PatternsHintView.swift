import SwiftUI

/// A bike-rental button whose result isn't obvious from its label, with and without a
/// hint. The good "End Ride" button says what it will do after its label ("Locks the
/// bike at this dock"). The bad "Swap" button doesn't, so the user has to guess what
/// it swaps.
struct PatternsHintView: View {
    var body: some View {
        PatternScreen("Hints") {
            Button("End Ride") {}
                .accessibilityHint("Locks the bike at this dock")
        } bad: {
            Button("Swap") {}
        }
    }
}
