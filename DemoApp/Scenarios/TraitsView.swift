import SwiftUI

/// Measures what XCUIVoiceOverService captures of VoiceOver's speech:
/// - a toggle: the trait and value on landing, only the value after a change, and the
///   full announcement again after moving away and back
/// - a button with a hint, which VoiceOver speaks after a pause
/// - buttons with long labels of numbered words ("w1 w2 …"), so any length cutoff
///   shows exactly where it falls and whether the trait after it survives
/// - a button with a custom action, which VoiceOver announces as "Actions available"
struct TraitsView: View {
    @State private var notifications = false

    static func words(_ count: Int) -> String {
        (1...count).map { "w\($0)" }.joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DemoTitle("Traits")
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Notifications", isOn: $notifications)
                    .accessibilityIdentifier("toggle")
                Divider()
                Button("Share") {}
                    .accessibilityHint("Shares this page")
                    .accessibilityIdentifier("hinted")
            }
            .demoCard()
            VStack(alignment: .leading, spacing: 14) {
                Button(Self.words(40)) {}
                    .lineLimit(1)
                    .accessibilityIdentifier("medium")
                Divider()
                Button(Self.words(150)) {}
                    .lineLimit(1)
                    .accessibilityIdentifier("long")
            }
            .demoCard()
            Button("Done") {}
                .buttonStyle(DemoPrimaryButtonStyle())
                .accessibilityIdentifier("done")
                // A custom action, so VoiceOver says "Actions available" here.
                .accessibilityAction(named: "Undo") {}
            Spacer()
        }
        .padding()
        .demoScreen()
    }
}
