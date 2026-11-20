public struct NetworkAlias: Codable, Sendable, Hashable {
    public let key: String
    public let displayName: String
    /// Compared after `NetworkNormalizer.normalize`.
    public let espnNames: [String]
    /// A channel matches when its normalized name equals one of these (normalized).
    public let channelNames: [String]
    /// Also match local affiliates "<channelName> <number or place> …".
    public let affiliatePrefix: Bool
    /// `false` = streaming service: never a broadcast match.
    public let matchable: Bool
    /// ESPN names that start with one of these (normalized) words also resolve to this alias ("DAZN CLE").
    public let espnPrefixes: [String]?

    public init(
        key: String, displayName: String, espnNames: [String], channelNames: [String], affiliatePrefix: Bool,
        matchable: Bool, espnPrefixes: [String]? = nil
    ) {
        self.key = key
        self.displayName = displayName
        self.espnNames = espnNames
        self.channelNames = channelNames
        self.affiliatePrefix = affiliatePrefix
        self.matchable = matchable
        self.espnPrefixes = espnPrefixes
    }
}
