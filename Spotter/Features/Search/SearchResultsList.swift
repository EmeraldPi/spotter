import SwiftUI
import SpotterModels
import SpotterSearch

/// The three labeled result sections with truncation footers. Each section is already bounded by the search core
/// (20 / 30 / 50), so plain `ForEach`es are fine.
struct SearchResultsList: View {
    let results: SearchResults
    /// A source explanation shown above the sections (never hides teams or games).
    var sourceNotice: LocalizedStringKey?
    var channelsProblem: String?
    var saveProblem: String?
    let onPlay: (ChannelSearchResult) -> Void

    var body: some View {
        List {
            if let saveProblem {
                Section { Label(saveProblem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            if let sourceNotice {
                Section {
                    SourcesBanner(text: sourceNotice)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                if results.teams.isEmpty {
                    Text("No matching teams").foregroundStyle(.secondary)
                }
                ForEach(results.teams) { SearchTeamRow(result: $0) }
            } header: {
                Text("Teams")
            } footer: {
                if results.hasMoreTeams {
                    Text("Showing the first \(results.teams.count) teams. Refine your search.")
                }
            }
            Section {
                if results.games.isEmpty {
                    Text("No games today or tomorrow").foregroundStyle(.secondary)
                }
                ForEach(results.games) { SearchGameRow(game: $0) }
            } header: {
                Text("Games")
            } footer: {
                if results.hasMoreGames {
                    Text("Showing the first \(results.games.count) games. Refine your search.")
                }
            }
            Section {
                if let channelsProblem {
                    Label(channelsProblem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                } else if results.channels.isEmpty {
                    Text("No matching channels").foregroundStyle(.secondary)
                }
                ForEach(results.channels) { result in
                    SearchChannelRow(result: result) { onPlay(result) }
                }
            } header: {
                Text("Channels")
            } footer: {
                if results.hasMoreChannels {
                    Text("Showing the first \(results.channels.count) channels. Refine your search.")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// Presentation guard: channels whose source is no longer enabled never show, even before the store's content
    /// revision or the persisted source flag catches up.
    static func restricting(_ results: SearchResults, to enabled: Set<SourceID>) -> SearchResults {
        guard results.channels.contains(where: { !enabled.contains($0.channel.sourceID) }) else { return results }
        return SearchResults(
            teams: results.teams, games: results.games,
            channels: results.channels.filter { enabled.contains($0.channel.sourceID) },
            hasMoreTeams: results.hasMoreTeams, hasMoreGames: results.hasMoreGames,
            hasMoreChannels: results.hasMoreChannels)
    }
}
