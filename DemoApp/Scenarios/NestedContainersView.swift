import SwiftUI

/// Containers at different depths, shaped like a weather screen: sibling cards at
/// the top level, a horizontal strip, and a section that holds two lists of its
/// own. For checking which containers the Containers rotor reaches from where.
struct NestedContainersView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Nested")
                    .font(.title)
                    .accessibilityAddTraits(.isHeader)

                card("Summary card") {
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
                    VStack(alignment: .leading, spacing: 8) {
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
                    Button("Map button") {}
                }

                Button("Done") {}
            }
            .padding()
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
