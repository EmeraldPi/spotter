import SpotterModels
import SwiftUI

/// Pin / unpin / Wrong Game buttons for a stream row; shared by its context menu and its VoiceOver actions.
struct StreamRowMenuButtons: View {
    let match: StreamMatch
    let gameID: String
    let networks: [NetworkRef]
    @Environment(MatchStore.self) private var matchStore

    var body: some View {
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
