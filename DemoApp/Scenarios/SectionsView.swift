import SwiftUI

/// Headings VoiceOver reads alike (two "Details"), enough rows that a walk from
/// the bottom has a long way back to the top, and a row with three custom actions.
struct SectionsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Sections")
                    .font(.title)
                    .accessibilityAddTraits(.isHeader)
                section("Details", rows: 12, prefix: "Alpha")
                section("Details", rows: 12, prefix: "Beta")
                Text("Notes")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("Message from Sam")
                    .accessibilityIdentifier("message")
                    .accessibilityAction(named: "Reply") {}
                    .accessibilityAction(named: "Archive") {}
                    .accessibilityAction(named: "Flag") {}
                Button("Done") {}
                    .accessibilityIdentifier("done")
            }
            .padding()
        }
        .accessibilityIdentifier("sectionsScroll")
    }

    private func section(_ title: String, rows: Int, prefix: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(1...rows, id: \.self) { Text("\(prefix) \($0)") }
        }
    }
}
