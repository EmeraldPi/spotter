public struct GameStatus: Codable, Sendable, Hashable {
    public let state: GameState
    public let shortDetail: String
    public let detail: String

    public init(state: GameState, shortDetail: String, detail: String) {
        self.state = state
        self.shortDetail = shortDetail
        self.detail = detail
    }
}
