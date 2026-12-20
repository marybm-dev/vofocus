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
            VStack(alignment: .leading, spacing: 16) {
                DemoTitle(title)
                section("Good", icon: "checkmark.circle.fill", color: .green) { good }
                section("Bad", icon: "xmark.circle.fill", color: .red) { bad }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(DemoStyle.background.ignoresSafeArea())
    }

    private func section(_ name: String, icon: String, color: Color,
                         @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(color)
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .demoCard()
    }
}
