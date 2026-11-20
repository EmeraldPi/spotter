import SwiftUI
import UIKit

struct ChannelLogoView: View {
    let url: URL?

    /// An image together with the URL it was loaded for.
    struct Loaded {
        let url: URL
        let image: UIImage
    }

    @Environment(\.channelLogoCache) private var cache
    @State private var loaded: Loaded?
    @ScaledMetric(relativeTo: .body) private var side = 40

    var body: some View {
        Group {
            if let image = Self.image(in: loaded, for: url) {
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
            guard let url else { loaded = nil; return }
            let image = await cache.image(for: url)
            // A superseded row task must never publish its (stale) result.
            guard !Task.isCancelled else { return }
            loaded = image.map { Loaded(url: url, image: $0) }
        }
    }

    /// The loaded image, only if it belongs to the URL currently shown.
    static func image(in loaded: Loaded?, for url: URL?) -> UIImage? {
        guard let loaded, loaded.url == url else { return nil }
        return loaded.image
    }
}
