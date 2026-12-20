import SwiftUI

/// Checks whether an XCUI tap still activates a control while VoiceOver is on: a
/// cart item whose quantity goes up by one with each press.
struct CounterView: View {
    @State private var count = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DemoTitle("Cart")
            HStack(spacing: 14) {
                DemoIcon(systemName: "cup.and.saucer.fill", color: .brown, size: 56)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Cold Brew, 32 oz")
                        .font(.headline)
                    Text("Quantity: \(count)")
                        .font(.title3.weight(.semibold))
                        .accessibilityIdentifier("count")
                    Button {
                        count += 1
                    } label: {
                        Label("Add one", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("increment")
                }
                Spacer()
            }
            .demoCard()
            Spacer()
        }
        .padding()
        .demoScreen()
    }
}
