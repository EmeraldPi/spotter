import SwiftUI
import UIKit

struct ChannelLogoView: View {
    let url: URL?

    @Environment(\.channelLogoCache) private var cache
    @State private var image: UIImage?
    @ScaledMetric(relativeTo: .body) private var side = 40

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().padding(4)
            } else {
                Image(systemName: "tv")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .background(.fill.tertiary, in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else { image = nil; return }
            image = await cache.image(for: url)
        }
    }
}
