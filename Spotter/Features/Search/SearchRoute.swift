import Foundation

/// A pushed destination inside the Search stack: the game page for one game.
struct SearchRoute: Hashable {
    let gameID: String

    init(gameID: String) { self.gameID = gameID }
}
