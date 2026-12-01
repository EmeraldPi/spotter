import Foundation
import Testing

@testable import CloudSync
@testable import SpotterModels

struct PreferencesSyncTests {
    static let a = StampTests.devA
    static let b = StampTests.devB
    static func st(_ m: Int64, _ c: UInt32 = 0, _ d: DeviceID = a) -> SyncStamp {
        SyncStamp(millis: m, counter: c, device: d)
    }
    static func team(_ league: String, _ id: String) -> FavoriteTeam {
        FavoriteTeam(key: TeamKey(leagueID: league, teamID: id), displayName: "\(league)-\(id)", abbreviation: id)
    }
    static let lakers = team("nba", "13")
    static let celtics = team("nba", "2")
    static let yankees = team("mlb", "10")

    // MARK: first join

    @Test func firstJoinUnionsFavoritesAndHidden() {
        let remote = PreferencesSyncDocument.seeded(
            from: Preferences(favoriteTeams: [Self.lakers], hiddenLeagueIDs: ["nfl"], leagueOrder: ["nba"],
                              appearance: .dark),
            stamp: Self.st(10, 0, Self.b))
        let local = Preferences(favoriteTeams: [Self.celtics], hiddenLeagueIDs: ["mlb"], leagueOrder: ["mlb"])
        let joined = remote.joining(local, stamp: Self.st(20))
        let p = joined.preferences
        #expect(Set(p.favoriteTeams.map(\.key)) == [Self.lakers.key, Self.celtics.key])
        #expect(p.hiddenLeagueIDs == ["nfl", "mlb"])
        #expect(p.leagueOrder == ["nba", "mlb"])
        #expect(p.appearance == .dark)  // established cloud value wins
    }

    @Test func joiningTouchesNothingWhenLocalIsSubset() {
        let remote = PreferencesSyncDocument.seeded(
            from: Preferences(favoriteTeams: [Self.lakers], hiddenLeagueIDs: ["nfl"], leagueOrder: ["nba"]),
            stamp: Self.st(10, 0, Self.b))
        let joined = remote.joining(
            Preferences(favoriteTeams: [Self.lakers], hiddenLeagueIDs: ["nfl"], leagueOrder: ["nba"]),
            stamp: Self.st(20))
        #expect(joined == remote)
    }

    // MARK: sets

    @Test func removalBeatsOlderAddAndReAddWins() {
        let base = Preferences(favoriteTeams: [Self.lakers])
        var doc = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let removed = Preferences()
        doc = doc.recording(from: base, to: removed, stamp: Self.st(2))
        #expect(doc.preferences.favoriteTeams.isEmpty)
        // A stale replica still holding the add at stamp 1 cannot resurrect it.
        let stale = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1, 0, Self.b))
        #expect(doc.merged(with: stale).preferences.favoriteTeams.isEmpty)
        #expect(stale.merged(with: doc).preferences.favoriteTeams.isEmpty)
        // Re-add after removal wins.
        let readded = doc.recording(from: removed, to: base, stamp: Self.st(3))
        #expect(readded.preferences.favoriteTeams == [Self.lakers])
        #expect(readded.merged(with: doc).preferences.favoriteTeams == [Self.lakers])
        #expect(doc.merged(with: readded).preferences.favoriteTeams == [Self.lakers])
    }

    @Test func hiddenLeaguesUnhideBeatsOlderHide() {
        let hidden = Preferences(hiddenLeagueIDs: ["nfl"])
        var doc = PreferencesSyncDocument.seeded(from: hidden, stamp: Self.st(1))
        doc = doc.recording(from: hidden, to: Preferences(), stamp: Self.st(2))
        #expect(doc.preferences.hiddenLeagueIDs.isEmpty)
        let stale = PreferencesSyncDocument.seeded(from: hidden, stamp: Self.st(1, 0, Self.b))
        #expect(doc.merged(with: stale).preferences.hiddenLeagueIDs.isEmpty)
    }

    // MARK: orders

    @Test func concurrentLeagueReordersKeepWinnerOrderThenLoserExtras() {
        let base = Preferences(leagueOrder: ["a", "b"])
        let seed = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let x = seed.recording(from: base, to: Preferences(leagueOrder: ["b", "a", "x"]), stamp: Self.st(5, 0, Self.a))
        let y = seed.recording(from: base, to: Preferences(leagueOrder: ["a", "y", "b"]), stamp: Self.st(6, 0, Self.b))
        let expected = ["a", "y", "b", "x"]  // y wins (newer); x's extra appended
        #expect(x.merged(with: y).preferences.leagueOrder == expected)
        #expect(y.merged(with: x).preferences.leagueOrder == expected)
    }

    @Test func concurrentFavoriteReordersAndAddsKeepEveryTeam() {
        let base = Preferences(favoriteTeams: [Self.lakers, Self.celtics])
        let seed = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let x = seed.recording(
            from: base, to: Preferences(favoriteTeams: [Self.celtics, Self.lakers]), stamp: Self.st(5, 0, Self.a))
        let y = seed.recording(
            from: base, to: Preferences(favoriteTeams: [Self.lakers, Self.celtics, Self.yankees]),
            stamp: Self.st(6, 0, Self.b))
        let one = x.merged(with: y).preferences.favoriteTeams
        let two = y.merged(with: x).preferences.favoriteTeams
        #expect(one == two)
        #expect(one.map(\.key) == [Self.lakers.key, Self.celtics.key, Self.yankees.key])
    }

    @Test func loserExtraFavoriteInOrderOnlyAppearsIfLive() {
        let base = Preferences(favoriteTeams: [Self.lakers, Self.celtics])
        let seed = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        // x removes celtics (order untouched); y reorders.
        let x = seed.recording(from: base, to: Preferences(favoriteTeams: [Self.lakers]), stamp: Self.st(5, 0, Self.a))
        let y = seed.recording(
            from: base, to: Preferences(favoriteTeams: [Self.celtics, Self.lakers]), stamp: Self.st(6, 0, Self.b))
        #expect(x.merged(with: y).preferences.favoriteTeams == [Self.lakers])
        #expect(y.merged(with: x).preferences.favoriteTeams == [Self.lakers])
    }

    @Test func favoritesNotInOrderSortDeterministically() {
        var doc = PreferencesSyncDocument.seeded(from: Preferences(), stamp: Self.st(1))
        doc.favorites.insert(Self.yankees, for: Self.yankees.key, at: Self.st(2))
        doc.favorites.insert(Self.lakers, for: Self.lakers.key, at: Self.st(2))
        doc.favorites.insert(Self.celtics, for: Self.celtics.key, at: Self.st(2))
        #expect(doc.preferences.favoriteTeams.map(\.key) == [Self.yankees.key, Self.lakers.key, Self.celtics.key])  // string order: "13" < "2"
    }

    // MARK: independent registers

    @Test func appearanceAndIntervalsAreIndependentLWW() {
        let base = Preferences()
        let seed = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let x = seed.recording(
            from: base, to: Preferences(appearance: .dark, refreshIntervals: .init(channelsHours: 48)),
            stamp: Self.st(5, 0, Self.a))
        let y = seed.recording(
            from: base, to: Preferences(refreshIntervals: .init(guideHours: 2)), stamp: Self.st(6, 0, Self.b))
        for merged in [x.merged(with: y), y.merged(with: x)] {
            let p = merged.preferences
            #expect(p.appearance == .dark)
            #expect(p.refreshIntervals.channelsHours == 48)
            #expect(p.refreshIntervals.guideHours == 2)
        }
    }

    @Test func invalidWireIntervalFallsBackPerField() throws {
        var doc = PreferencesSyncDocument.seeded(from: Preferences(), stamp: Self.st(1))
        doc.channelsHours = LWWRegister(value: 9999, stamp: Self.st(2))
        doc.guideHours = LWWRegister(value: 3, stamp: Self.st(2))
        let intervals = doc.preferences.refreshIntervals
        #expect(intervals.channelsHours == SourceRefreshIntervals.defaultChannelsHours)
        #expect(intervals.guideHours == 3)
    }

    // MARK: recording

    @Test func recordingStampsOnlyChangedFields() {
        let base = Preferences(
            favoriteTeams: [Self.lakers], hiddenLeagueIDs: ["nfl"], leagueOrder: ["a"], appearance: .light)
        let seed = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        var edited = base
        edited.appearance = .dark
        let doc = seed.recording(from: base, to: edited, stamp: Self.st(9))
        #expect(doc.appearance.stamp == Self.st(9))
        #expect(doc.favoriteOrder.stamp == Self.st(1))
        #expect(doc.leagueOrder.stamp == Self.st(1))
        #expect(doc.channelsHours.stamp == Self.st(1))
        #expect(doc.guideHours.stamp == Self.st(1))
        #expect(doc.favorites.stamp(for: Self.lakers.key) == Self.st(1))
        #expect(doc.hiddenLeagues.stamp(for: "nfl") == Self.st(1))
        #expect(seed.recording(from: base, to: base, stamp: Self.st(9)) == seed)
    }

    @Test func recordingStampsOnlyTheChangedInterval() {
        let base = Preferences()
        let seed = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let doc = seed.recording(
            from: base, to: Preferences(refreshIntervals: .init(guideHours: 8)), stamp: Self.st(4))
        #expect(doc.guideHours.stamp == Self.st(4))
        #expect(doc.channelsHours.stamp == Self.st(1))
    }

    @Test func pureFavoriteRemovalDoesNotRestampOrder() {
        let base = Preferences(favoriteTeams: [Self.lakers, Self.celtics])
        let seed = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let doc = seed.recording(from: base, to: Preferences(favoriteTeams: [Self.celtics]), stamp: Self.st(3))
        #expect(doc.favoriteOrder.stamp == Self.st(1))
        #expect(doc.preferences.favoriteTeams == [Self.celtics])
    }

    // MARK: projection

    @Test func projectionRoundTripsToleranceFixture() throws {
        // Legacy file: no appearance, no intervals, one damaged interval field.
        let json = """
            {"favoriteTeams":[{"key":{"leagueID":"nba","teamID":"13"},"displayName":"Lakers","abbreviation":"LAL"},
                              {"key":{"leagueID":"mlb","teamID":"10"},"displayName":"Yankees","abbreviation":"NYY"}],
             "hiddenLeagueIDs":["nfl","nhl"],"leagueOrder":["nba","mlb","unknown-future"],
             "refreshIntervals":{"channelsHours":"bad","guideHours":6}}
            """
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        let doc = PreferencesSyncDocument.seeded(from: prefs, stamp: Self.st(1))
        #expect(doc.preferences == prefs)
        // And across the canonical wire.
        let decoded = try SyncCoding.decode(PreferencesSyncDocument.self, from: SyncCoding.encode(doc))
        #expect(decoded == doc)
        #expect(decoded.preferences == prefs)
    }

    @Test func seedingDeduplicatesDuplicateFavoriteKeys() {
        let dup = Preferences(favoriteTeams: [Self.lakers, Self.celtics, Self.lakers])
        let projected = PreferencesSyncDocument.seeded(from: dup, stamp: Self.st(1)).preferences
        #expect(projected.favoriteTeams == [Self.lakers, Self.celtics])
    }

    // MARK: merge laws

    @Test func mergeIsCommutativeAssociativeIdempotent() {
        let base = Preferences(favoriteTeams: [Self.lakers], hiddenLeagueIDs: ["nfl"], leagueOrder: ["a", "b"])
        let seed = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let x = seed.recording(
            from: base,
            to: Preferences(
                favoriteTeams: [Self.lakers, Self.celtics], hiddenLeagueIDs: [], leagueOrder: ["b", "a", "x"],
                appearance: .dark),
            stamp: Self.st(5, 0, Self.a))
        let y = seed.recording(
            from: base,
            to: Preferences(
                favoriteTeams: [Self.yankees, Self.lakers], hiddenLeagueIDs: ["nfl", "nhl"],
                leagueOrder: ["y", "a", "b"], refreshIntervals: .init(channelsHours: 12)),
            stamp: Self.st(6, 0, Self.b))
        let z = seed.recording(
            from: base, to: Preferences(leagueOrder: ["q"], appearance: .light), stamp: Self.st(7, 0, Self.a))
        let docs = [x, y, z]
        for p in docs {
            #expect(p.merged(with: p) == p)
            for q in docs {
                #expect(p.merged(with: q) == q.merged(with: p))
                for r in docs {
                    #expect(p.merged(with: q).merged(with: r) == p.merged(with: q.merged(with: r)))
                }
            }
        }
    }

    // MARK: wire allowlist

    static let allowedKeys: Set<String> = [
        "favorites", "favoriteOrder", "hiddenLeagues", "leagueOrder", "leagueOrderMembers", "appearance", "channelsHours", "guideHours",
        "entries", "tombstones", "key", "element", "stamp", "id", "value",
        "leagueID", "teamID", "displayName", "abbreviation", "millis", "counter", "device",
    ]

    static func objectKeys(_ any: Any) -> Set<String> {
        if let dict = any as? [String: Any] {
            return Set(dict.keys).union(dict.values.flatMap { objectKeys($0) })
        }
        if let array = any as? [Any] { return Set(array.flatMap { objectKeys($0) }) }
        return []
    }

    @Test func encodedBytesContainNoKeyOutsideTheAllowlist() throws {
        let base = Preferences(
            favoriteTeams: [Self.lakers, Self.celtics, Self.yankees], hiddenLeagueIDs: ["nfl", "nhl"],
            leagueOrder: ["nba"], appearance: .dark, refreshIntervals: .init(channelsHours: 12, guideHours: 2))
        var doc = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        var edited = base
        edited.removeFavorite(Self.celtics.key)  // tombstone for a favorite; lakers/yankees stay live
        edited.hiddenLeagueIDs.remove("nhl")  // tombstone for a hidden league; nfl stays live
        doc = doc.recording(from: base, to: edited, stamp: Self.st(2))
        let data = try SyncCoding.encode(doc)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(
            Set(object.keys)
                == ["favorites", "favoriteOrder", "hiddenLeagues", "leagueOrder", "leagueOrderMembers", "appearance",
                    "channelsHours", "guideHours"])
        for field in ["favorites", "hiddenLeagues"] {
            let set = try #require(object[field] as? [String: Any])
            #expect(Set(set.keys) == ["entries", "tombstones"])
            #expect(try #require(set["entries"] as? [Any]).isEmpty == false)
            #expect(try #require(set["tombstones"] as? [Any]).isEmpty == false)
        }
        let keys = Self.objectKeys(object)
        #expect(keys.subtracting(Self.allowedKeys).isEmpty)
        // A live FavoriteTeam payload is encoded in full.
        #expect(keys.isSuperset(of: ["leagueID", "teamID", "displayName", "abbreviation", "element", "key", "id"]))
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("http"))
    }

    // MARK: fix round 1

    @Test func joiningBaselinesOnTheCloudProjection() {
        let x = PreferencesSyncDocument.seeded(from: Preferences(leagueOrder: ["a"]), stamp: Self.st(5, 0, Self.a))
        let y = PreferencesSyncDocument.seeded(from: Preferences(leagueOrder: ["b", "c"]), stamp: Self.st(1, 0, Self.b))
        let cloud = x.merged(with: y)
        #expect(cloud.preferences.leagueOrder == ["a", "b", "c"])
        let joined = cloud.joining(Preferences(leagueOrder: ["c"]), stamp: Self.st(20))
        #expect(joined.preferences.leagueOrder == ["a", "b", "c"])
        #expect(joined.leagueOrder.stamp == cloud.leagueOrder.stamp)
        #expect(joined == cloud)
    }

    @Test func joiningFavoritesBaselinesOnTheCloudProjection() {
        let fx = PreferencesSyncDocument.seeded(from: Preferences(favoriteTeams: [Self.lakers]), stamp: Self.st(5, 0, Self.a))
        var fy = PreferencesSyncDocument.seeded(from: Preferences(), stamp: Self.st(1, 0, Self.b))
        fy.favorites.insert(Self.celtics, for: Self.celtics.key, at: Self.st(2, 0, Self.b))
        let cloud = fx.merged(with: fy)  // celtics live but unnamed by the winning order
        let before = cloud.preferences.favoriteTeams
        let joined = cloud.joining(Preferences(favoriteTeams: [Self.celtics]), stamp: Self.st(20))
        #expect(joined.preferences.favoriteTeams == before)
        #expect(joined.favoriteOrder.stamp == cloud.favoriteOrder.stamp)
    }

    @Test func tombstoneBlockedJoinLeavesTheOrderAlone() {
        let a = Self.lakers, b = Self.celtics, c = Self.yankees
        var cloud = PreferencesSyncDocument.seeded(
            from: Preferences(favoriteTeams: [a, b, c]), stamp: Self.st(1, 0, Self.b))
        cloud.favorites.remove(b.key, at: Self.st(5, 0, Self.b))
        #expect(cloud.preferences.favoriteTeams == [a, c])
        let joined = cloud.joining(Preferences(favoriteTeams: [b]), stamp: Self.st(3))
        #expect(joined.preferences.favoriteTeams == [a, c])
        #expect(joined.favoriteOrder == cloud.favoriteOrder)
        #expect(joined.favoriteOrder.stamp == Self.st(1, 0, Self.b))
        #expect(joined == cloud)
    }

    @Test func memberInvariantHoldsAtSettersAndDecode() throws {
        var doc = PreferencesSyncDocument.seeded(from: Preferences(leagueOrder: ["x"]), stamp: Self.st(1))
        doc.leagueOrderMembers = []
        #expect(doc.leagueOrderMembers == ["x"])
        doc.leagueOrder = LWWRegister(value: ["q", "p"], stamp: Self.st(2))
        #expect(doc.leagueOrderMembers == ["p", "q", "x"])
        // Decoding a payload whose members omit an order ID repairs it.
        var json = try #require(
            try JSONSerialization.jsonObject(with: SyncCoding.encode(doc)) as? [String: Any])
        json["leagueOrderMembers"] = ["x"]
        let decoded = try SyncCoding.decode(
            PreferencesSyncDocument.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.leagueOrderMembers == ["p", "q", "x"])
        json["leagueOrderMembers"] = nil
        let absent = try SyncCoding.decode(
            PreferencesSyncDocument.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(absent.leagueOrderMembers == ["p", "q"])
    }

    @Test func damagedMemberListConvergesUnderBothGroupings() {
        func doc(_ order: [String], _ m: Int64) -> PreferencesSyncDocument {
            PreferencesSyncDocument.seeded(from: Preferences(leagueOrder: order), stamp: Self.st(m))
        }
        let x = doc(["x"], 1)
        var y = doc(["y"], 2)
        y.leagueOrderMembers = []  // the reviewer's damaged replica
        let z = doc(["z"], 3)
        #expect(x.merged(with: y).merged(with: z) == x.merged(with: y.merged(with: z)))
        #expect(x.merged(with: y).merged(with: z).preferences.leagueOrder == ["z", "x", "y"])
    }

    @Test func encodingIsByteStable() throws {
        let base = Preferences(favoriteTeams: [Self.lakers, Self.celtics], hiddenLeagueIDs: ["a", "b", "c"])
        let doc = PreferencesSyncDocument.seeded(from: base, stamp: Self.st(1))
        #expect(try SyncCoding.encode(doc) == SyncCoding.encode(doc))
    }
}
