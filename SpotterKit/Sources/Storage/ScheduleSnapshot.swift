import Foundation
import SpotterModels

/// The last successfully fetched schedule, cached for instant launch.
public struct ScheduleSnapshot: Codable, Sendable, Equatable {
    public let fetchedAt: Date
    public let games: [Game]

    public init(fetchedAt: Date, games: [Game]) {
        self.fetchedAt = fetchedAt
        self.games = games
    }
}
