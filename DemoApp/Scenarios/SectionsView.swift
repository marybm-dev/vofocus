import SwiftUI

/// A delivery tracker with headings VoiceOver reads alike (each package has a
/// "Details" heading), enough rows that a walk from the bottom has a long way back to
/// the top, and a message with three custom actions.
struct SectionsView: View {
    private static let events = [
        "Order placed", "Payment confirmed", "Packed", "Label created", "Picked up",
        "Departed facility", "In transit", "Arrived at hub", "Sorted", "Departed hub",
        "Arrived nearby", "Out for delivery",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DemoTitle("Deliveries")
                package("Desk Lamp", icon: "lamp.desk.fill", color: .orange, day: 14)
                package("Running Shoes", icon: "shoeprints.fill", color: .blue, day: 15)
                Text("Notes")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .top, spacing: 12) {
                    DemoIcon(systemName: "message.fill", color: .green)
                    Text("Message from Sam")
                        .font(.body.weight(.medium))
                        .accessibilityIdentifier("message")
                        .accessibilityAction(named: "Reply") {}
                        .accessibilityAction(named: "Archive") {}
                        .accessibilityAction(named: "Flag") {}
                    Spacer()
                }
                .demoCard()
                Button("Done") {}
                    .buttonStyle(DemoPrimaryButtonStyle())
                    .accessibilityIdentifier("done")
            }
            .padding()
        }
        .background(DemoStyle.background.ignoresSafeArea())
        .accessibilityIdentifier("sectionsScroll")
    }

    private func package(_ name: String, icon: String, color: Color, day: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                DemoIcon(systemName: icon, color: color)
                Text(name).font(.headline)
            }
            Text("Details")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(Self.events.enumerated()), id: \.offset) { index, event in
                HStack(spacing: 10) {
                    Circle()
                        .fill(index == Self.events.count - 1 ? color : Color.secondary.opacity(0.4))
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text("Dec \(day + index / 6), \(event)")
                        .font(.subheadline)
                }
            }
        }
        .demoCard()
    }
}
