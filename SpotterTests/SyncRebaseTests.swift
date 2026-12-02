import Foundation
import SpotterModels
import Testing
@testable import Spotter

/// Every field of the three-way rebase: `base` is what the engine saw, `theirs` the outcome, `mine` the live
/// store after the user's mid-pass edit. Remote changes are kept, the edit wins.
struct SyncRebaseTests {
    private func team(_ id: String) -> FavoriteTeam {
        FavoriteTeam(key: TeamKey(leagueID: "nba", teamID: id), displayName: id, abbreviation: id)
    }

    private func ids(_ prefs: Preferences) -> [String] { prefs.favoriteTeams.map(\.key.teamID) }

    // MARK: Preferences

    @Test func favoritesKeepRemoteAddsAndTheUsersAddAndRemove() {
        let base = Preferences(favoriteTeams: [team("A"), team("B")])
        let theirs = Preferences(favoriteTeams: [team("A"), team("B"), team("R")])  // remote added R
        let mine = Preferences(favoriteTeams: [team("A"), team("U")])  // user removed B, added U
        #expect(ids(SyncRebase.preferences(base: base, theirs: theirs, mine: mine)) == ["A", "R", "U"])
    }

    @Test func aFavoritesReorderByTheUserWinsAndRemoteAddsFollow() {
        let base = Preferences(favoriteTeams: [team("A"), team("B"), team("C")])
        let theirs = Preferences(favoriteTeams: [team("A"), team("B"), team("C"), team("R")])
        let mine = Preferences(favoriteTeams: [team("C"), team("A"), team("B")])
        #expect(ids(SyncRebase.preferences(base: base, theirs: theirs, mine: mine)) == ["C", "A", "B", "R"])
    }

    @Test func hiddenLeaguesUnionRemoteAndUserAddsAndHonorTheUsersUnhide() {
        let base = Preferences(hiddenLeagueIDs: ["nba", "nhl"])
        let theirs = Preferences(hiddenLeagueIDs: ["nba", "nhl", "mlb"])  // remote hid mlb
        let mine = Preferences(hiddenLeagueIDs: ["nba", "epl"])  // user unhid nhl, hid epl
        #expect(SyncRebase.preferences(base: base, theirs: theirs, mine: mine).hiddenLeagueIDs == ["nba", "mlb", "epl"])
    }

    @Test func aLeagueOrderEditByTheUserWinsAndRemoteOnlyEntriesFollow() {
        let base = Preferences(leagueOrder: ["nba", "nhl"])
        let theirs = Preferences(leagueOrder: ["nba", "nhl", "mlb"])
        let mine = Preferences(leagueOrder: ["nhl", "nba"])
        #expect(SyncRebase.preferences(base: base, theirs: theirs, mine: mine).leagueOrder == ["nhl", "nba", "mlb"])
        // Untouched by the user: the remote value stands.
        #expect(SyncRebase.preferences(base: base, theirs: theirs, mine: base).leagueOrder == ["nba", "nhl", "mlb"])
    }

    @Test func appearanceTheUsersChangeWinsOtherwiseTheRemoteOneStands() {
        let base = Preferences(appearance: .system)
        let theirs = Preferences(appearance: .light)
        #expect(SyncRebase.preferences(base: base, theirs: theirs, mine: Preferences(appearance: .dark)).appearance == .dark)
        #expect(SyncRebase.preferences(base: base, theirs: theirs, mine: base).appearance == .light)
    }

    @Test func refreshIntervalsTheUsersChangeWinsOtherwiseTheRemoteOneStands() {
        let base = Preferences()
        var remote = Preferences()
        remote.refreshIntervals = SourceRefreshIntervals(channelsHours: 48, guideHours: 6)
        var edited = Preferences()
        edited.refreshIntervals = SourceRefreshIntervals(channelsHours: 12, guideHours: 2)
        #expect(SyncRebase.preferences(base: base, theirs: remote, mine: edited).refreshIntervals == edited.refreshIntervals)
        #expect(SyncRebase.preferences(base: base, theirs: remote, mine: base).refreshIntervals == remote.refreshIntervals)
    }

    @Test func anUntouchedStoreTakesTheOutcomeUnchanged() {
        let base = Preferences(favoriteTeams: [team("A")], hiddenLeagueIDs: ["nba"], leagueOrder: ["nba"], appearance: .dark)
        var theirs = base
        theirs.favoriteTeams.append(team("R"))
        theirs.hiddenLeagueIDs.insert("nhl")
        theirs.leagueOrder = ["nhl", "nba"]
        theirs.appearance = .light
        #expect(SyncRebase.preferences(base: base, theirs: theirs, mine: base) == theirs)
    }

    // MARK: Overrides

    private let sourceA = SourceID.new()
    private func channel(_ key: String) -> ChannelID { ChannelID(sourceID: sourceA, key: key) }
    private func pin(_ network: String, _ key: String) -> NetworkPin {
        NetworkPin(networkKey: network, sourceID: sourceA, channelID: channel(key))
    }

    @Test func pinsKeepRemotePinsAndTheUsersAddRepointAndUnpin() {
        let base = MatchOverrides(pins: [pin("espn", "1"), pin("abc", "1"), pin("cbs", "1")])
        let theirs = MatchOverrides(pins: base.pins + [pin("fox", "9")])  // remote pinned fox
        let mine = MatchOverrides(pins: [pin("espn", "1"), pin("abc", "2"), pin("nbc", "3")])  // unpinned cbs, repointed abc, added nbc
        let result = SyncRebase.overrides(base: base, theirs: theirs, mine: mine).pins
        #expect(Set(result) == [pin("espn", "1"), pin("abc", "2"), pin("nbc", "3"), pin("fox", "9")])
        #expect(result.count == 4)
    }

    @Test func exclusionsKeepRemoteOnesAndTheUsersAddAndRemoval() {
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let a = GameExclusion(gameID: "g1", channelID: channel("1"), createdAt: when)
        let b = GameExclusion(gameID: "g2", channelID: channel("2"), createdAt: when)
        let remote = GameExclusion(gameID: "g3", channelID: channel("3"), createdAt: when)
        let user = GameExclusion(gameID: "g4", channelID: channel("4"), createdAt: when)
        let base = MatchOverrides(exclusions: [a, b])
        let theirs = MatchOverrides(exclusions: [a, b, remote])
        let mine = MatchOverrides(exclusions: [a, user])  // user restored b, excluded g4
        let result = SyncRebase.overrides(base: base, theirs: theirs, mine: mine).exclusions
        #expect(Set(result) == [a, remote, user])
        #expect(result.count == 3)
    }

    // MARK: Sources

    private func source(_ id: SourceID, _ name: String, enabled: Bool = true) -> Source {
        Source(id: id, name: name, kind: .m3u, isEnabled: enabled, addedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func sourcesKeepRemoteAddsAndRenamesAndTheUsersRenameEnableAndRemoval() {
        let a = SourceID.new(), b = SourceID.new(), e = SourceID.new(), f = SourceID.new(), c = SourceID.new()
        let base = [source(a, "A"), source(b, "B"), source(e, "E"), source(f, "F")]
        let theirs = [source(a, "PhoneA"), source(b, "B"), source(e, "PhoneE"), source(f, "F"), source(c, "C")]
        let mine = [source(a, "A"), source(e, "TVE"), source(f, "F", enabled: false)]  // removed b, renamed e, disabled f
        let result = SyncRebase.sources(base: base, theirs: theirs, mine: mine)
        #expect(result.map(\.id) == [a, e, f, c])
        #expect(result.map(\.name) == ["PhoneA", "TVE", "F", "C"])  // remote rename kept, same-source conflict: the edit
        #expect(result.first { $0.id == f }?.isEnabled == false)
    }

    @Test func aMoveByTheUserKeepsItsOrderAndALocalAddIsNotTouched() {
        let a = SourceID.new(), b = SourceID.new(), d = SourceID.new()
        let base = [source(a, "A"), source(b, "B")]
        let theirs = base
        let mine = [source(b, "B"), source(a, "A"), source(d, "D")]
        #expect(SyncRebase.sources(base: base, theirs: theirs, mine: mine).map(\.id) == [b, a])
    }

    @Test func untouchedSourcesTakeTheOutcomeUnchanged() {
        let a = SourceID.new(), c = SourceID.new()
        let base = [source(a, "A")]
        let theirs = [source(a, "Renamed"), source(c, "C")]
        #expect(SyncRebase.sources(base: base, theirs: theirs, mine: base) == theirs)
    }
}
