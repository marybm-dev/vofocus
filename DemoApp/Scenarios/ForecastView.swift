import SwiftUI

/// A forecast list like a weather app's. Two things in it have tripped up agents:
///
/// - Each day row is one VoiceOver element whose label ("Saturday, Mostly Clear, high of
///   59, low of 46") differs from the button inside it ("Sat, 46°, 59°"), which is the
///   label XCUI shows. Swiping until VoiceOver says the button's label never finds it.
/// - With `-VOTip YES`, a tip bubble ("Tap for More Detail") sits over Saturday's row,
///   so a tap on the row lands on the tip and nothing opens.
///
/// - With `-VOSearch YES`, it opens with a search field focused and the keyboard up,
///   as a weather app does when it was left mid-search. VoiceOver then starts on the
///   field without saying the app's name.
///
/// The rows start below the fold, after a 24-item hourly container at least as tall
/// as the screen (an iPad's included): the rotor's Containers (or Headings) setting
/// gets past it in one swipe.
struct ForecastView: View {
    struct Day: Identifiable {
        let name: String
        let short: String
        let summary: String
        let low: Int
        let high: Int
        var id: String { name }
        var rowLabel: String { "\(name), \(summary), high of \(high), low of \(low)" }
    }

    static let days = [
        Day(name: "Today", short: "Today", summary: "Drizzle", low: 51, high: 66),
        Day(name: "Saturday", short: "Sat", summary: "Mostly Clear", low: 46, high: 59),
        Day(name: "Sunday", short: "Sun", summary: "Partly Cloudy", low: 47, high: 56),
        Day(name: "Monday", short: "Mon", summary: "Clear", low: 43, high: 64),
    ]

    @State private var opened: Day?
    @State private var showsTip = UserDefaults.standard.bool(forKey: "VOTip")
    @State private var query = ""
    @FocusState private var searching: Bool
    private let startsInSearch = UserDefaults.standard.bool(forKey: "VOSearch")
    private let rowHeight: CGFloat = 52
    @State private var visibleHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if startsInSearch {
                    TextField("Search for a city", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .focused($searching)
                        .accessibilityIdentifier("search")
                }
                Text("Forecast")
                    .font(.title)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(0..<24, id: \.self) { hour in
                        Text("\(hour):00, \(50 + hour % 8)°")
                    }
                }
                .frame(minHeight: visibleHeight, alignment: .top)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Hourly Forecast")
                Text("10-Day Forecast")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Self.days) { day in
                        row(day)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Daily Forecast")
                .overlay(alignment: .top) {
                    if showsTip { tip.offset(y: rowHeight + 10) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
        .onAppear { if startsInSearch { searching = true } }
        .sheet(item: $opened) { day in
            VStack(spacing: 16) {
                Button("Close") { opened = nil }
                    .accessibilityIdentifier("close")
                Text("\(day.name) Detail")
                    .font(.title)
                    .accessibilityAddTraits(.isHeader)
                ForEach([9, 12, 15], id: \.self) { hour in
                    Text("\(hour):00, \(day.low + hour / 3)°")
                }
            }
            .padding()
        }
    }

    private func row(_ day: Day) -> some View {
        HStack {
            Button {
                opened = day
            } label: {
                HStack {
                    Text(day.short)
                    Spacer()
                    Text("\(day.low)°")
                    Text("\(day.high)°")
                }
                .frame(height: rowHeight)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(day.short), \(day.low)°, \(day.high)°")
            Image(systemName: "chevron.right")
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(day.rowLabel)
        .accessibilityHint("Double-tap for more")
    }

    private var tip: some View {
        HStack {
            Image(systemName: "chart.xyaxis.line")
            Text("Tap for More Detail")
            Spacer()
            Button {
                showsTip = false
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("tip.close")
        }
        .padding(12)
        .frame(width: 290, height: 60)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("TipView")
    }
}
