public struct ChannelID: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// Builds `"<sourceID>/<stableKey>"`.
    public init(sourceID: SourceID, key: String) {
        self.rawValue = "\(sourceID.rawValue.uuidString)/\(key)"
    }

    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
