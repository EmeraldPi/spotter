import Foundation

public struct Channel: Identifiable, Codable, Sendable, Hashable {
    public let id: ChannelID
    public let sourceID: SourceID
    public let name: String
    public let normalizedName: String
    public let tvgID: String?
    public let tvgName: String?
    public let logoURL: URL?
    public let group: String?
    public let number: Int?
    public let quality: StreamQuality
    public let isBackup: Bool
    /// Secret-bearing; only ever stored encrypted.
    public let streamURL: URL
    /// Set by the guide linker. Consumers must treat an ID with no matching `GuideChannel` as unlinked
    /// (the cached guide and channel list can briefly disagree after a partial save).
    public var guideChannelID: String?

    public init(
        id: ChannelID,
        sourceID: SourceID,
        name: String,
        normalizedName: String,
        tvgID: String? = nil,
        tvgName: String? = nil,
        logoURL: URL? = nil,
        group: String? = nil,
        number: Int? = nil,
        quality: StreamQuality = .unknown,
        isBackup: Bool = false,
        streamURL: URL,
        guideChannelID: String? = nil
    ) {
        self.id = id
        self.sourceID = sourceID
        self.name = name
        self.normalizedName = normalizedName
        self.tvgID = tvgID
        self.tvgName = tvgName
        self.logoURL = logoURL
        self.group = group
        self.number = number
        self.quality = quality
        self.isBackup = isBackup
        self.streamURL = streamURL
        self.guideChannelID = guideChannelID
    }
}
