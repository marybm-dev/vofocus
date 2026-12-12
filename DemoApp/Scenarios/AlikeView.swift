import SwiftUI

/// Neighbors whose speech starts the same way: a "Search" label above a "Search"
/// field, and two headings read "Store Hours" and "Store Hours, Heading level 2".
/// A walk has to keep each one, and mustn't take the repeated words for a loop.
struct AlikeView: View {
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Speech Alike")
                .font(.title)
                .accessibilityAddTraits(.isHeader)
            Text("Search")
            TextField("Search", text: $query)
                .textFieldStyle(.roundedBorder)
            Text("Store Hours")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Open every day")
            Text("Store Hours")
                .font(.subheadline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h2)
            Text("Closed on holidays")
            Button("Done") {}
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}
