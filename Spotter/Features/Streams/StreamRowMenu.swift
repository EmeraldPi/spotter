import SwiftUI
import SpotterModels

struct StreamRowMenu: ViewModifier {
    let match: StreamMatch
    let gameID: String
    let networks: [NetworkRef]
    @Environment(MatchStore.self) private var matchStore

    func body(content: Content) -> some View {
        content.contextMenu {
            let items = StreamRowMenuItems.items(
                for: match, network: match.kind == .broadcast ? match.network : nil, networks: networks,
                overrides: matchStore.overrides)
            ForEach(items, id: \.network.key) { item in
                if item.isPinned {
                    Button("Stop Always Using for \(item.network.displayName)", systemImage: "pin.slash") {
                        matchStore.unpin(item.network, sourceID: match.channel.sourceID)
                    }
                } else {
                    Button("Always Use for \(item.network.displayName)", systemImage: "pin") {
                        matchStore.pin(match, to: item.network)
                    }
                }
            }
            Button("Wrong Game", systemImage: "xmark.circle", role: .destructive) {
                matchStore.markWrongGame(match.channel.id, gameID: gameID)
            }
        }
    }
}

extension View {
    func streamRowMenu(for match: StreamMatch, gameID: String, networks: [NetworkRef]) -> some View {
        modifier(StreamRowMenu(match: match, gameID: gameID, networks: networks))
    }
}
