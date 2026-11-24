import SwiftUI

struct TVRootView: View {
    @State private var selection: AppTab = InitialTabArgument.value ?? .games

    var body: some View {
        TabView(selection: $selection) {
            Tab("Games", systemImage: "sportscourt", value: AppTab.games) {
                TVPendingTabView(title: "Games")
            }
            Tab("Multiview", systemImage: "rectangle.split.2x2", value: AppTab.multiview) {
                TVPendingTabView(title: "Multiview")
            }
            Tab("Sources", systemImage: "antenna.radiowaves.left.and.right", value: AppTab.sources) {
                TVPendingTabView(title: "Sources")
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                TVPendingTabView(title: "Settings")
            }
            Tab(value: AppTab.search, role: .search) {
                TVPendingTabView(title: "Search")
            }
        }
    }
}
