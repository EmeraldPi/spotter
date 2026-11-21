/// How old IPTV channel lists and guides may get before a refresh is due.
/// Each field is validated independently; an out-of-range value falls back to
/// its own default (never clamped) without touching the valid sibling.
public struct SourceRefreshIntervals: Codable, Sendable, Hashable {
    public static let defaultChannelsHours = 24
    public static let defaultGuideHours = 4
    public static let channelsHoursRange = 1...168
    public static let guideHoursRange = 1...24

    public private(set) var channelsHours: Int
    public private(set) var guideHours: Int

    public init(
        channelsHours: Int = SourceRefreshIntervals.defaultChannelsHours,
        guideHours: Int = SourceRefreshIntervals.defaultGuideHours
    ) {
        self.channelsHours = Self.channelsHoursRange.contains(channelsHours) ? channelsHours : Self.defaultChannelsHours
        self.guideHours = Self.guideHoursRange.contains(guideHours) ? guideHours : Self.defaultGuideHours
    }

    public var channelsMaxAge: Duration { .seconds(channelsHours * 3600) }
    public var guideMaxAge: Duration { .seconds(guideHours * 3600) }

    private enum CodingKeys: String, CodingKey {
        case channelsHours, guideHours
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Missing, null or wrongly typed values fall back per field.
        let channels = (try? container.decode(Int.self, forKey: .channelsHours)) ?? Self.defaultChannelsHours
        let guide = (try? container.decode(Int.self, forKey: .guideHours)) ?? Self.defaultGuideHours
        self.init(channelsHours: channels, guideHours: guide)
    }
}
