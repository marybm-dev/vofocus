import SwiftUI

/// A forecast list like a weather app's. Two things in it have tripped up agents:
///
/// - Each day row is one VoiceOver element whose label ("Saturday, Mostly Clear, high of
///   59, low of 46") differs from the button inside it ("Sat, 46°, 59°"), which is the
///   label XCUI shows. Swiping until VoiceOver says the button's label never finds it.
/// - With `-VOTip YES`, a tip bubble ("Tap a day to see it hour by hour") sits over Saturday's row,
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
        Day(name: "Tuesday", short: "Tue", summary: "Showers", low: 48, high: 57),
        Day(name: "Wednesday", short: "Wed", summary: "Windy", low: 45, high: 60),
        Day(name: "Thursday", short: "Thu", summary: "Sunny", low: 44, high: 67),
    ]

    /// An hour's label and symbol: "9 AM", "Noon", "3 PM".
    static func hour(_ hour: Int) -> (label: String, symbol: String, temperature: Int) {
        let label = switch hour {
        case 0: "Midnight"
        case 12: "Noon"
        case 1..<12: "\(hour) AM"
        default: "\(hour - 12) PM"
        }
        let symbol = (7..<18).contains(hour) ? (hour % 5 == 0 ? "cloud.sun.fill" : "sun.max.fill") : "moon.fill"
        // Warmest mid-afternoon, coolest before dawn.
        let temperature = 51 + Int((8 * cos(Double(hour - 15) * .pi / 12)).rounded())
        return (label, symbol, temperature)
    }

    @State private var opened: Day?
    @State private var showsTip = UserDefaults.standard.bool(forKey: "VOTip")
    @State private var query = ""
    @FocusState private var searching: Bool
    private let startsInSearch = UserDefaults.standard.bool(forKey: "VOSearch")
    private let rowHeight: CGFloat = 52
    @State private var visibleHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if startsInSearch {
                    TextField("Search for a city", text: $query)
                        .padding(12)
                        .background(DemoStyle.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                        .focused($searching)
                        .accessibilityIdentifier("search")
                }
                Text("Forecast")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<24, id: \.self) { offset in
                        // From 8 AM, through the night, to 7 AM.
                        let item = Self.hour((offset + 8) % 24)
                        HStack {
                            Text(item.label)
                                .frame(width: 84, alignment: .leading)
                            Image(systemName: item.symbol)
                                .symbolRenderingMode(item.symbol == "moon.fill" ? .monochrome : .multicolor)
                                .foregroundStyle(item.symbol == "moon.fill" ? Color.indigo : Color.primary)
                                .frame(width: 28)
                                .accessibilityHidden(true)
                            Spacer()
                            Text("\(item.temperature)°")
                                .fontWeight(.semibold)
                        }
                        .padding(.vertical, 10)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(item.label), \(item.temperature)°")
                        if offset < 23 { Divider() }
                    }
                }
                .demoCard(padding: 16)
                .frame(minHeight: visibleHeight, alignment: .top)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Hourly forecast")
                Text("This Week")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Self.days) { day in
                        row(day)
                        if day.id != Self.days.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 16)
                .background(DemoStyle.cardBackground, in: RoundedRectangle(cornerRadius: DemoStyle.cornerRadius))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Weekly forecast")
                .overlay(alignment: .top) {
                    if showsTip { tip.offset(y: rowHeight + 10) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(DemoStyle.background.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
        .onAppear { if startsInSearch { searching = true } }
        .sheet(item: $opened) { day in
            VStack(alignment: .leading, spacing: 16) {
                Button("Close") { opened = nil }
                    .accessibilityIdentifier("close")
                Text(day.name)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("\(day.summary), high of \(day.high)°, low of \(day.low)°")
                    .foregroundStyle(.secondary)
                VStack(spacing: 0) {
                    ForEach([9, 12, 15], id: \.self) { hour in
                        HStack {
                            Text(Self.hour(hour).label)
                            Spacer()
                            Text("\(day.low + hour / 3)°").fontWeight(.semibold)
                        }
                        .padding(.vertical, 10)
                        .accessibilityElement(children: .combine)
                    }
                }
                .demoCard()
                Spacer()
            }
            .padding()
            .demoScreen()
        }
    }

    private func row(_ day: Day) -> some View {
        HStack {
            Button {
                opened = day
            } label: {
                HStack {
                    Text(day.short)
                        .fontWeight(.medium)
                        .frame(width: 56, alignment: .leading)
                    Image(systemName: Self.symbol(for: day.summary))
                        .symbolRenderingMode(.multicolor)
                        .accessibilityHidden(true)
                    Spacer()
                    Text("\(day.low)°")
                        .foregroundStyle(.secondary)
                    Capsule()
                        .fill(LinearGradient(colors: [.teal, .orange], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 64, height: 5)
                        .accessibilityHidden(true)
                    Text("\(day.high)°")
                        .fontWeight(.semibold)
                }
                .foregroundStyle(.primary)
                .frame(height: rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(day.short), \(day.low)°, \(day.high)°")
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(day.rowLabel)
        .accessibilityHint("Double-tap for more")
    }

    private static func symbol(for summary: String) -> String {
        switch summary {
        case "Drizzle", "Showers": "cloud.drizzle.fill"
        case "Partly Cloudy", "Mostly Clear": "cloud.sun.fill"
        case "Windy": "wind"
        default: "sun.max.fill"
        }
    }

    private var tip: some View {
        HStack {
            Image(systemName: "hand.tap.fill")
                .foregroundStyle(Color.accentColor)
            Text("Tap a day to see it hour by hour")
                .font(.subheadline)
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
