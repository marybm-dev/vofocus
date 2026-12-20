import SwiftUI

/// A bike-rental card of three lines, combined into one element and left as fragments.
/// The good card uses `.accessibilityElement(children: .combine)`, so VoiceOver reads
/// it in one stop ("Bike 12, Dock 4, Battery full"). The bad card takes three swipes,
/// and a fragment such as "Battery low" doesn't say which bike it belongs to.
struct PatternsGroupingView: View {
    var body: some View {
        PatternScreen("Grouping") {
            BikeCard(bike: "Bike 12", dock: "Dock 4", battery: "Battery full")
                .accessibilityElement(children: .combine)
        } bad: {
            BikeCard(bike: "Bike 31", dock: "Dock 9", battery: "Battery low")
        }
    }
}

private struct BikeCard: View {
    let bike: String
    let dock: String
    let battery: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(bike).font(.headline)
            Text(dock)
            Text(battery).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(DemoStyle.background, in: RoundedRectangle(cornerRadius: 12))
    }
}
