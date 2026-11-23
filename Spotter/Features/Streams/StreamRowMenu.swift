import SwiftUI
import SpotterModels

struct StreamRowMenu: ViewModifier {
    let match: StreamMatch
    let gameID: String
    let networks: [NetworkRef]

    func body(content: Content) -> some View {
        content
            .contextMenu { StreamRowMenuButtons(match: match, gameID: gameID, networks: networks) }
            .accessibilityActions { StreamRowMenuButtons(match: match, gameID: gameID, networks: networks) }
    }
}

extension View {
    func streamRowMenu(for match: StreamMatch, gameID: String, networks: [NetworkRef]) -> some View {
        modifier(StreamRowMenu(match: match, gameID: gameID, networks: networks))
    }
}
