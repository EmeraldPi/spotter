import SwiftUI

struct SearchPlaceholderView: View {
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ContentUnavailableView("Search arrives later", systemImage: "magnifyingglass")
                .navigationTitle("Search")
                .searchable(text: $query)
        }
    }
}
