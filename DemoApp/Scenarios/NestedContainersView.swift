import SwiftUI

/// Containers at different depths, shaped like a town's weather screen: sibling cards at
/// the top level, a horizontal strip, and a section that holds two lists of its
/// own. For checking which containers the Containers rotor reaches from where.
/// `-VOHeadings YES` also puts a heading in each container, at each depth, for
/// checking which headings the Headings rotor reaches from where.
struct NestedContainersView: View {
    private let headings = UserDefaults.standard.bool(forKey: "VOHeadings")

    private static let days: [(name: String, symbol: String, low: Int, high: Int)] = [
        ("Mon", "sun.max.fill", 44, 63), ("Tue", "cloud.sun.fill", 46, 60),
        ("Wed", "cloud.drizzle.fill", 47, 55), ("Thu", "cloud.sun.fill", 45, 58),
        ("Fri", "sun.max.fill", 43, 64),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DemoTitle("Pine Valley")

                card("Summary card") {
                    heading("Right Now")
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("58°, Partly Cloudy")
                            .font(.title2.weight(.semibold))
                        Image(systemName: "cloud.sun.fill")
                            .symbolRenderingMode(.multicolor)
                            .accessibilityHidden(true)
                    }
                    Button("Full Report") {}
                }

                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(1...8, id: \.self) { index in
                            let hour = 8 + index
                            Button(hour < 12 ? "\(hour) AM" : hour == 12 ? "Noon" : "\(hour - 12) PM") {}
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Hourly strip")
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Next 5 Days")
                        .font(.headline)
                        .accessibilityAddTraits(headings ? .isHeader : [])
                    VStack(alignment: .leading, spacing: 8) {
                        heading("Daily")
                        ForEach(Self.days, id: \.name) { day in
                            Button {} label: {
                                HStack {
                                    Text(day.name)
                                        .fontWeight(.medium)
                                        .frame(width: 48, alignment: .leading)
                                    Image(systemName: day.symbol)
                                        .symbolRenderingMode(.multicolor)
                                        .frame(width: 28)
                                        .accessibilityHidden(true)
                                    Spacer()
                                    Text("\(day.low)° / \(day.high)°")
                                        .foregroundStyle(.secondary)
                                }
                                .foregroundStyle(.primary)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(day.name), low \(day.low)°, high \(day.high)°")
                            Divider()
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Daily list")
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Air Quality") {}
                        Button("UV Index") {}
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Details list")
                }
                .demoCard()
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Forecast section")

                card("Map card") {
                    heading("Radar")
                    Button("Open Map") {}
                }

                heading("More")
                Button("Done") {}
                    .buttonStyle(DemoPrimaryButtonStyle())
            }
            .padding()
        }
        .background(DemoStyle.background.ignoresSafeArea())
    }

    /// A heading, only with `-VOHeadings YES`.
    @ViewBuilder private func heading(_ text: String) -> some View {
        if headings {
            Text(text).font(.headline).accessibilityAddTraits(.isHeader)
        }
    }

    private func card(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .demoCard()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
    }
}
