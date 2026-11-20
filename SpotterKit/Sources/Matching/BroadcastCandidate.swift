import SpotterModels

public struct BroadcastCandidate: Sendable, Hashable {
    public let channelIndex: Int
    public let network: NetworkRef
    public let isNational: Bool
    public let score: Int

    public init(channelIndex: Int, network: NetworkRef, isNational: Bool, score: Int) {
        self.channelIndex = channelIndex
        self.network = network
        self.isNational = isNational
        self.score = score
    }
}
