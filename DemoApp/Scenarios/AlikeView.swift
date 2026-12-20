import SwiftUI

/// Neighbors whose speech starts the same way: a "Departure city" label above a
/// "Departure city" field, and two headings read "Timetable" and "Timetable, Heading
/// level 2". A walk has to keep each one, and mustn't take the repeated words for a loop.
struct AlikeView: View {
    @State private var city = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DemoTitle("Ferry Times")
            VStack(alignment: .leading, spacing: 8) {
                Text("Departure city")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("Departure city", text: $city)
                    .padding(12)
                    .background(DemoStyle.background, in: RoundedRectangle(cornerRadius: 10))
            }
            .demoCard()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    DemoIcon(systemName: "ferry.fill", color: .blue, size: 30)
                    Text("Timetable")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
                Text("Ferries leave on the hour")
                Divider()
                HStack(spacing: 10) {
                    DemoIcon(systemName: "cloud.bolt.rain.fill", color: .gray, size: 30)
                    Text("Timetable")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHeading(.h2)
                }
                Text("No sailings in a storm")
                    .foregroundStyle(.secondary)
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
