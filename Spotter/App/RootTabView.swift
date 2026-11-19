import SwiftUI

struct RootTabView: View {
    @State private var selection: AppTab = .games
    @State private var searchText = ""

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
                SearchPlaceholderView(query: searchText)
            }
        }
        .searchable(text: $searchText)
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(\.openTab, OpenTabAction { selection = $0 })
    }
}
