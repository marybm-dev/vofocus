import SwiftUI

/// The baseline: a heading and three buttons stacked top to bottom, shaped like a
/// book's table of contents. VoiceOver should read them in this order: the title,
/// then Chapter One, Two and Three.
struct StaticOrderView: View {
    private let chapters: [(title: String, color: Color)] = [
        ("Chapter One", .orange),
        ("Chapter Two", .teal),
        ("Chapter Three", .indigo),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: [.indigo, .purple], startPoint: .top, endPoint: .bottom))
                    .frame(width: 72, height: 104)
                    .overlay(Image(systemName: "book.closed.fill").font(.title).foregroundStyle(.white.opacity(0.9)))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                    .accessibilityHidden(true)
                Text("The Lighthouse Keeper")
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 12) {
                ForEach(chapters, id: \.title) { chapter in
                    Button {} label: {
                        HStack(spacing: 14) {
                            DemoIcon(systemName: "headphones", color: chapter.color)
                            Text(chapter.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(chapter.color)
                                .accessibilityHidden(true)
                        }
                        .demoCard(padding: 14)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
        }
        .padding()
        .demoScreen()
    }
}
