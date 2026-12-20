import SwiftUI
import UIKit

/// The demo's shared look: a grouped background, rounded cards and a few accent
/// colors, so each screen reads like a real app. None of it adds anything VoiceOver
/// reads: backgrounds and shapes aren't elements, and every image here is decorative.
enum DemoStyle {
    static let cornerRadius: CGFloat = 16
    static let background = Color(uiColor: .systemGroupedBackground)
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
}

extension View {
    /// A rounded card on the grouped background.
    func demoCard(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DemoStyle.cardBackground, in: RoundedRectangle(cornerRadius: DemoStyle.cornerRadius))
    }

    /// The whole screen's background.
    func demoScreen() -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(DemoStyle.background.ignoresSafeArea())
    }
}

/// A large screen title, read as a heading.
struct DemoTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.largeTitle.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A rounded icon tile, hidden from VoiceOver.
struct DemoIcon: View {
    let systemName: String
    var color: Color = .accentColor
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28))
            .accessibilityHidden(true)
    }
}

/// A full-width button style for a screen's main action.
struct DemoPrimaryButtonStyle: ButtonStyle {
    var color: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(color.opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 14))
    }
}
