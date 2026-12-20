import SwiftUI

/// Adjustable controls, which VoiceOver users change with a one-finger swipe up or
/// down. XCUIVoiceOverService has no increment or decrement, so this checks whether
/// a synthesized swipe reaches VoiceOver as one.
struct AdjustableView: View {
    @State private var servings = 2
    @State private var volume = 50.0

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DemoTitle("Adjust Recipe")
            // A custom adjustable element: swipe up adds a serving, down removes one.
            HStack {
                DemoIcon(systemName: "person.2.fill", color: .orange)
                Text("Servings")
                    .font(.headline)
                Spacer()
                Text("\(servings)")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
            }
            .demoCard()
            .accessibilityElement()
            .accessibilityLabel("Servings")
            .accessibilityValue("\(servings)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: servings = min(servings + 1, 10)
                case .decrement: servings = max(servings - 1, 1)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("servings")
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    DemoIcon(systemName: "flame.fill", color: .red)
                    Text("Spice level: \(Int(volume))")
                        .font(.headline)
                        .accessibilityIdentifier("volume-readout")
                }
                Slider(value: $volume, in: 0...100, step: 10) { Text("Spice level") }
                    .tint(.red)
                    .accessibilityIdentifier("volume")
            }
            .demoCard()
            Spacer()
        }
        .padding()
        .demoScreen()
    }
}
