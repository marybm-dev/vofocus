import SwiftUI

/// Containers at different depths, shaped like a weather screen: sibling cards at
/// the top level, a horizontal strip, and a section that holds two lists of its
/// own. For checking which containers the Containers rotor reaches from where.
/// `-VOHeadings YES` also puts a heading in each container, at each depth, for
/// checking which headings the Headings rotor reaches from where.
struct NestedContainersView: View {
    private let headings = UserDefaults.standard.bool(forKey: "VOHeadings")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Nested")
                    .font(.title)
                    .accessibilityAddTraits(.isHeader)

                card("Summary card") {
                    heading("Summary heading")
                    Text("Summary text")
                    Button("Summary button") {}
                }

                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(1...8, id: \.self) { hour in
                            Button("Hour \(hour)") {}
                        }
                    }
                    .padding(.horizontal)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Hourly strip")
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Forecast section title")
                        .accessibilityAddTraits(headings ? .isHeader : [])
                    VStack(alignment: .leading, spacing: 8) {
                        heading("Daily heading")
                        ForEach(1...5, id: \.self) { day in
                            Button("Day \(day)") {}
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Daily list")
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Detail A") {}
                        Button("Detail B") {}
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Details list")
                }
                .padding()
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Forecast section")

                card("Map card") {
                    heading("Map heading")
                    Button("Map button") {}
                }

                heading("Footer heading")
                Button("Done") {}
            }
            .padding()
        }
    }

    /// A heading, only with `-VOHeadings YES`.
    @ViewBuilder private func heading(_ text: String) -> some View {
        if headings {
            Text(text).font(.headline).accessibilityAddTraits(.isHeader)
        }
    }

    private func card(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
    }
}
