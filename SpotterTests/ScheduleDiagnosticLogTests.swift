import ESPNClient
import Foundation
import SpotterModels
import Testing
@testable import Spotter

struct ScheduleDiagnosticLogTests {
    private let query = LeagueQuery(sport: .soccer, leagueSlug: nil)

    private func summary(_ games: Int) -> ScheduleFetchEvent {
        .queryFinished(
            ScheduleQueryDiagnostic(
                query: query, outcome: .ok, attemptsUsed: 1, requestCount: 1, duration: .seconds(1), gameCount: games,
                timestamp: Date(timeIntervalSince1970: 0), attempts: []))
    }

    private func games(_ entry: ScheduleDiagnosticLogEntry) -> Int {
        guard case .queryFinished(let q) = entry.event else { return -1 }
        return q.gameCount
    }

    @Test func ringRetainsNewestTwoHundred() {
        var log = ScheduleDiagnosticLog(capacity: 200)
        var ids: [UUID] = []
        for index in 0..<201 { ids.append(log.append(summary(index)).id) }
        let entries = log.entriesNewestFirst
        #expect(entries.count == 200)
        #expect(entries.map(games) == Array((1...200).reversed()))
        #expect(entries.map(\.id) == Array(ids.dropFirst().reversed()))
        #expect(!entries.map(\.id).contains(ids[0]))
        #expect(log.entriesNewestFirst == entries)  // stable identities across reads
    }

    @Test func emptyAndPartialRingsReadNewestFirst() {
        var log = ScheduleDiagnosticLog(capacity: 3)
        #expect(log.entriesNewestFirst.isEmpty)
        log.append(summary(1))
        log.append(summary(2))
        #expect(log.entriesNewestFirst.map(games) == [2, 1])
    }

    @Test func removingDetailsKeepsSummariesInOrderWithIdentity() {
        var log = ScheduleDiagnosticLog(capacity: 4)
        let a = log.append(summary(1))
        log.append(.retryScheduled(query: query, urlIndex: 0, timestamp: .now))
        let b = log.append(summary(2))
        log.append(.retryScheduled(query: query, urlIndex: 1, timestamp: .now))
        log.removeRequestDetails()
        #expect(log.entriesNewestFirst.map(\.id) == [b.id, a.id])
        let c = log.append(summary(3))
        #expect(log.entriesNewestFirst.map(\.id) == [c.id, b.id, a.id])
        for index in 4..<9 { log.append(summary(index)) }
        #expect(log.entriesNewestFirst.map(games) == [8, 7, 6, 5])
    }
}
