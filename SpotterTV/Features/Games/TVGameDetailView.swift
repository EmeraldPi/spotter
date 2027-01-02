import SwiftUI
import SpotterModels

struct TVGameDetailView: View {
    let gameID: String
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.openTab) private var openTab
    @State private var chosen: MatchKind? = InitialStreamKindArgument.value
    @FocusState private var watchFocused: Bool

    var body: some View {
        let game = scheduleStore.game(id: gameID)
        let isLive = game?.isLive ?? false

        Group {
            if let game {
                ScrollView {
                    VStack(alignment: .leading, spacing: 40) {
                        TVScrollingTitle(title: game.matchupShortTitle)
                        TVGameHeaderView(game: game)
                            .focusSection()
                        TVGameStreamsSection(game: game, chosen: $chosen, watchFocus: $watchFocused)
                        // After the streams in focus order, so it can never steal the initial focus from Watch.
                        Button("Multiview", systemImage: "rectangle.split.2x2") { openTab(.multiview) }
                            // Full width, so Down from the centered Search Channels button reaches it.
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .focusSection()
                    }
                    .padding(.horizontal, 80)
                    .padding(.vertical, 40)
                }
                .defaultFocus($watchFocused, true)
                .onAppear { watchFocused = true }
                .toolbar(.hidden, for: .navigationBar)
            } else {
                ContentUnavailableView("Game not found", systemImage: "sportscourt")
            }
        }
        .liveScoreLease(needsPolling: isLive)
    }
}
