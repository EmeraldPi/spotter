import SwiftUI

struct SearchPlaceholderView: View {
    @Bindable var navigation: SearchNavigationState

    var body: some View {
        NavigationStack(path: $navigation.path) {
            ContentUnavailableView("Search arrives later", systemImage: "magnifyingglass")
                .navigationTitle("Search")
                .searchable(text: $navigation.query, prompt: Text("Search teams, games, channels"))
        }
    }
}
