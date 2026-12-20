import SwiftUI

/// A custom confirmation dialog, made accessible and not, in a plant-care app. Both
/// halves open the same-looking dialog over the screen. The good one is modal
/// (`.isModal`), so VoiceOver stays inside it, and moves VoiceOver focus to its title
/// with `@AccessibilityFocusState`, so VoiceOver reads "Delete Fern?" as it opens. The
/// bad one is neither: VoiceOver stays on the button that opened it and says nothing,
/// and swiping goes on to the screen behind the dialog as if it weren't there.
struct PatternsAlertView: View {
    enum Plant: String { case fern = "Fern", cactus = "Cactus" }

    @State private var open: Plant?
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        PatternScreen("Dialogs") {
            Button("Delete Fern") { open = .fern }
        } bad: {
            Button("Delete Cactus") { open = .cactus }
        }
        .overlay {
            if let plant = open {
                ZStack {
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    dialog(for: plant)
                }
            }
        }
    }

    @ViewBuilder
    private func dialog(for plant: Plant) -> some View {
        let good = plant == .fern
        VStack(spacing: 16) {
            Text("Delete \(plant.rawValue)?")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            Text("Its watering log goes too.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Keep") { open = nil }
                    .buttonStyle(.bordered)
                Button("Delete", role: .destructive) { open = nil }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
        .padding(40)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(good ? .isModal : [])
        .onAppear { if good { titleFocused = true } }
    }
}
