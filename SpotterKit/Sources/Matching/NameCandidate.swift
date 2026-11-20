import SpotterModels

public struct NameCandidate: Sendable, Hashable {
    public let sourceIndex: Int
    /// Local to `sources[sourceIndex].channels`.
    public let channelIndex: Int
    public let score: Int

    public init(sourceIndex: Int, channelIndex: Int, score: Int) {
        self.sourceIndex = sourceIndex
        self.channelIndex = channelIndex
        self.score = score
    }
}
