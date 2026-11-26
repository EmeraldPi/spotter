import SwiftUI
import SpotterModels
import SpotterSearch

/// The three labeled result sections with truncation footers: the phone `SearchResultsList`'s parameters, sections and copy
/// with TV rows. Each section is already bounded by the search core (20 / 30 / 50), so plain `ForEach`es are fine.
struct TVSearchResultsList: View {
    let results: SearchResults
    /// A source explanation shown above the sections (never hides teams or games).
    var sourceNotice: LocalizedStringKey?
    var channelsProblem: String?
    var saveProblem: String?
    var isSearching = false
    var focus: FocusState<ChannelSearchResult.ID?>.Binding?
    let onPlay: (ChannelSearchResult) -> Void

    var body: some View {
        // A `ScrollView` of focus sections, not a `List`: a list cell is one focus stop on tvOS 27.2, so a team's star could
        // not be reached beside its link.
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                if isSearching {
                    ProgressView("Searching…")
                }
                if let saveProblem {
                    Label(saveProblem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                if let sourceNotice {
                    TVSourcesBanner(text: sourceNotice)
                }
                section("Teams", footer: results.hasMoreTeams ? "Showing the first \(results.teams.count) teams. Refine your search." : nil) {
                    if results.teams.isEmpty {
                        Text("No matching teams").foregroundStyle(.secondary)
                    }
                    ForEach(Array(results.teams.enumerated()), id: \.element.id) { index, team in
                        TVSearchTeamRow(result: team, index: index)
                    }
                }
                section("Games", footer: results.hasMoreGames ? "Showing the first \(results.games.count) games. Refine your search." : nil) {
                    if results.games.isEmpty {
                        Text("No games today or tomorrow").foregroundStyle(.secondary)
                    }
                    ForEach(results.games) { SearchGameRow(game: $0).buttonStyle(.card) }
                }
                section("Channels", footer: results.hasMoreChannels ? "Showing the first \(results.channels.count) channels. Refine your search." : nil) {
                    if let channelsProblem {
                        Label(channelsProblem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    } else if results.channels.isEmpty {
                        Text("No matching channels").foregroundStyle(.secondary)
                    }
                    ForEach(Array(results.channels.enumerated()), id: \.element.id) { index, result in
                        TVSearchChannelRow(result: result, index: index, focus: focus) { onPlay(result) }
                    }
                }
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 24)
        }
    }

    private func section<Content: View>(
        _ title: LocalizedStringKey, footer: LocalizedStringKey?, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            content()
            if let footer {
                Text(footer).font(.callout).foregroundStyle(.secondary)
            }
        }
        .focusSection()
    }

    /// Presentation guard: channels whose source is no longer enabled never show, even before the store's content revision
    /// or the persisted source flag catches up. The same rule as the phone's `SearchResultsList.restricting` (that file is
    /// iOS-only), duplicated here and pinned by `TVSearchResultsListTests`.
    static func restricting(_ results: SearchResults, to enabled: Set<SourceID>) -> SearchResults {
        guard results.channels.contains(where: { !enabled.contains($0.channel.sourceID) }) else { return results }
        return SearchResults(
            teams: results.teams, games: results.games,
            channels: results.channels.filter { enabled.contains($0.channel.sourceID) },
            hasMoreTeams: results.hasMoreTeams, hasMoreGames: results.hasMoreGames,
            hasMoreChannels: results.hasMoreChannels)
    }
}
