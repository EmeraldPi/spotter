import SwiftUI

struct LiveBadge: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "circle.fill")
            .labelStyle(LiveBadgeLabelStyle())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassEffect(.regular.tint(.red.opacity(0.6)))
    }
}

private struct LiveBadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 6)).foregroundStyle(.red)
            configuration.title
        }
    }
}
