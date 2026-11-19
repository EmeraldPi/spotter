import SwiftUI

struct RootTabView: View {
    @State private var selection: AppTab = .games
    @State private var searchQuery = ""

    var body: some View {
        TabView(selection: $selection) {
            Tab("Games", systemImage: "sportscourt", value: AppTab.games) {
                GamesPlaceholderView()
            }
            Tab("Multiview", systemImage: "rectangle.split.2x2", value: AppTab.multiview) {
                MultiviewPlaceholderView()
            }
            Tab("Sources", systemImage: "antenna.radiowaves.left.and.right", value: AppTab.sources) {
                SourcesPlaceholderView()
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsPlaceholderView()
            }
            Tab(value: AppTab.search, role: .search) {
                SearchPlaceholderView(query: searchQuery)
            }
        }
        .searchable(text: $searchQuery, prompt: Text("Search teams, games, channels"))
        // Selecting the search tab focuses the field and raises the keyboard,
        // instead of waiting for a second tap on the field.
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(\.openTab, OpenTabAction { selection = $0 })
    }
}
