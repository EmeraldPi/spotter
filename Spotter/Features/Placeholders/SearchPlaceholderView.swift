import SwiftUI

struct SearchPlaceholderView: View {
    @Binding var query: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView("Search arrives later", systemImage: "magnifyingglass")
                .navigationTitle("Search")
                .searchable(text: $query, prompt: Text("Search teams, games, channels"))
        }
    }
}
