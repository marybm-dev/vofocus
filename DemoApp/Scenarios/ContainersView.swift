import SwiftUI
import UIKit

/// Two cards that VoiceOver treats as containers, between a heading and a footer
/// button: one SwiftUI (`.accessibilityElement(children: .contain)`), one UIKit
/// (`accessibilityContainerType = .semanticGroup`). Swiping right goes through every
/// element; with the rotor on Containers, swiping down should skip from card to card.
struct ContainersView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Checkout")
                .font(.title)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 12) {
                Text("Ship to").font(.headline)
                Button("Edit address") {}
                Button("Choose speed") {}
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Shipping card")
            .accessibilityIdentifier("shipping-card")

            PaymentCard()
                .frame(height: 150)
                .accessibilityIdentifier("payment-card")

            Button("Place order") {}
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("place-order")
        }
        .padding()
    }
}

/// The UIKit card: a semantic-group container with a label of its own.
private struct PaymentCard: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemBackground
        card.layer.cornerRadius = 12
        card.accessibilityContainerType = .semanticGroup
        card.accessibilityLabel = "Payment card"

        let title = UILabel()
        title.text = "Pay with"
        title.font = .preferredFont(forTextStyle: .headline)
        let stack = UIStackView(arrangedSubviews: [title, button("Edit card"), button("Apply gift card")])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: card.centerYAnchor),
        ])
        return card
    }

    func updateUIView(_ view: UIView, context: Context) {}

    private func button(_ title: String) -> UIButton {
        UIButton(configuration: .plain(), primaryAction: UIAction(title: title) { _ in })
    }
}
