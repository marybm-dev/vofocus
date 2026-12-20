import SwiftUI

/// Submitting the form without a name shows an error below the button and moves
/// VoiceOver focus to it with `@AccessibilityFocusState`.
struct SwiftUIErrorView: View {
    @State private var name = ""
    @State private var showError = false
    @AccessibilityFocusState private var errorFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DemoTitle("Create Account")
            TextField("Name", text: $name)
                .textContentType(.name)
                .padding(14)
                .background(DemoStyle.cardBackground, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(showError ? Color.red : Color.clear, lineWidth: 1.5)
                }
            Button("Continue") {
                showError = name.isEmpty
                guard showError else { return }
                // Focus can't move to the error until it's in the hierarchy, so wait
                // one short beat. Skipping this delay is a common real-world bug.
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    errorFocused = true
                }
            }
            .buttonStyle(DemoPrimaryButtonStyle())
            .accessibilityIdentifier("submit")
            if showError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .accessibilityHidden(true)
                    Text("Name is required")
                        .accessibilityIdentifier("error")
                        .accessibilityFocused($errorFocused)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.red)
            }
            Spacer()
        }
        .padding()
        .demoScreen()
    }
}
