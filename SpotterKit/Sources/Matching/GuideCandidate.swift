import SpotterModels

public struct GuideCandidate: Sendable, Hashable {
    /// Index into the `sources` the `GuideIndex` was built from.
    public let sourceIndex: Int
    /// Index into `sources[sourceIndex].channels`.
    public let channelIndex: Int
    public let programme: Programme
    public let score: Int

    public init(sourceIndex: Int, channelIndex: Int, programme: Programme, score: Int) {
        self.sourceIndex = sourceIndex
        self.channelIndex = channelIndex
        self.programme = programme
        self.score = score
    }
}
