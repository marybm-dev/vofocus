import SwiftUI

/// A list whose last row starts off screen and has commas in its label. VoiceOver
/// speaks a combined label with spaces before the commas ("Toppings , Fresh Basil ,
/// …") while the accessibility label has none, so tools that compare the two exactly
/// can't find the row. The details fill at least the screen's height, so the row
/// starts off screen on a tall iPad too.
struct LongListView: View {
    @State private var status = "Margherita pizza, serves 2, about 40 minutes"
    @State private var visibleHeight: CGFloat = 0

    private static let steps = [
        "Mix the flour, salt and yeast in a large bowl",
        "Add warm water and olive oil",
        "Stir until a shaggy dough forms",
        "Knead for 8 minutes until smooth",
        "Cover and let rise for 1 hour",
        "Heat the oven to 500°F with a stone inside",
        "Punch down the dough and halve it",
        "Stretch one half into a 12-inch round",
        "Spread a thin layer of tomato sauce",
        "Tear the mozzarella over the sauce",
        "Drizzle with olive oil",
        "Slide onto the hot stone",
        "Bake for 8 to 10 minutes",
        "Rest for 2 minutes before slicing",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DemoTitle("Recipe")
                Text(status)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("status")
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(Color.orange))
                                .accessibilityHidden(true)
                            Text("Step \(index + 1): \(step)")
                        }
                    }
                }
                .demoCard()
                .frame(minHeight: visibleHeight, alignment: .top)
                Button {
                    status = "Toppings opened"
                    // Delayed so VoiceOver's own response to the activation doesn't cut it off.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        AccessibilityNotification.Announcement("Toppings opened").post()
                    }
                } label: {
                    HStack(spacing: 12) {
                        DemoIcon(systemName: "leaf.fill", color: .green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Toppings").font(.headline)
                            Text("Fresh Basil")
                            Text("and 2 more").foregroundStyle(.secondary)
                        }
                        .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .demoCard()
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("toppings")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(DemoStyle.background.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
    }
}
