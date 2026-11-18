import Foundation
import SpotterModels
import Testing

@testable import Storage

struct JSONFileStoreTests {
    private func withTempDirectory(_ body: (URL) async throws -> Void) async throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await body(dir)
    }

    private func sampleGame() -> Game {
        let league = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
        func competitor(_ team: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: team), displayName: team, shortName: team, abbreviation: team,
                location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: nil, isHome: home)
        }
        return Game(
            id: "1", league: league, startDate: Date(timeIntervalSince1970: 1_800_000_000), name: "a at h", shortName: "a@h",
            status: GameStatus(state: .scheduled, shortDetail: "", detail: ""),
            away: competitor("a", home: false), home: competitor("h", home: true), broadcasts: [])
    }

    @Test func missingFileLoadsNil() async throws {
        try await withTempDirectory { dir in
            let store = JSONFileStore<Preferences>(fileURL: dir.appending(path: "p.json"))
            let loaded = try await store.load()
            #expect(loaded == nil)
        }
    }

    @Test func saveThenLoadRoundTrips() async throws {
        try await withTempDirectory { dir in
            let key = TeamKey(leagueID: "basketball/nba", teamID: "9")
            var prefs = Preferences()
            prefs.toggleFavorite(FavoriteTeam(key: key, displayName: "Team", abbreviation: "TM"))
            prefs.setHidden(true, leagueID: "hockey/nhl")
            prefs.leagueOrder = ["basketball/nba"]
            let prefStore = JSONFileStore<Preferences>(fileURL: dir.appending(path: "p.json"))
            try await prefStore.save(prefs)
            let loadedPrefs = try await prefStore.load()
            #expect(loadedPrefs == prefs)

            let snapshot = ScheduleSnapshot(fetchedAt: Date(timeIntervalSince1970: 1_800_000_100), games: [sampleGame()])
            let snapStore = JSONFileStore<ScheduleSnapshot>(fileURL: dir.appending(path: "s.json"))
            try await snapStore.save(snapshot)
            let loadedSnap = try await snapStore.load()
            #expect(loadedSnap == snapshot)
        }
    }

    @Test func saveCreatesParentDirectories() async throws {
        try await withTempDirectory { dir in
            let url = dir.appending(path: "a/b/c.json")
            let store = JSONFileStore<Preferences>(fileURL: url)
            try await store.save(Preferences())
            #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        }
    }

    @Test func corruptFileThrows() async throws {
        try await withTempDirectory { dir in
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appending(path: "p.json")
            try Data("not json".utf8).write(to: url)
            let store = JSONFileStore<Preferences>(fileURL: url)
            await #expect(throws: (any Error).self) { try await store.load() }
        }
    }

    @Test func locationsAreNamedFiles() {
        #expect(StorageLocation.preferencesFile.lastPathComponent == "preferences.json")
        #expect(StorageLocation.scheduleCacheFile.lastPathComponent == "schedule.json")
    }
}
