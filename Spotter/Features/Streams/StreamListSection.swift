import SwiftUI
import SpotterModels

struct StreamListSection: View {
    let title: String?
    let matches: [StreamMatch]
    let gameID: String
    let networks: [NetworkRef]
    let onPlay: (StreamMatch) -> Void
    let onAddToMultiview: (StreamMatch) -> Void

    var body: some View {
        if !matches.isEmpty {
            LazyVStack(alignment: .leading, spacing: 4) {
                if let title {
                    Text(title)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(matches) { match in
                    if match.id != matches.first?.id { Divider() }
                    StreamRow(
                        match: match, gameID: gameID, networks: networks,
                        onPlay: { onPlay(match) }, onAddToMultiview: { onAddToMultiview(match) })
                }
            }
        }
    }
}
