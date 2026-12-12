import SwiftUI

/// Neighbors whose speech starts the same way: a "Departure city" label above a
/// "Departure city" field, and two headings read "Timetable" and "Timetable, Heading
/// level 2". A walk has to keep each one, and mustn't take the repeated words for a loop.
struct AlikeView: View {
    @State private var city = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Speech Alike")
                .font(.title)
                .accessibilityAddTraits(.isHeader)
            Text("Departure city")
            TextField("Departure city", text: $city)
                .textFieldStyle(.roundedBorder)
            Text("Timetable")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Ferries leave on the hour")
            Text("Timetable")
                .font(.subheadline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h2)
            Text("No sailings in a storm")
            Button("Done") {}
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}
