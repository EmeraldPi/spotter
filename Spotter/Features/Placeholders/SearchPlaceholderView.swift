import SwiftUI

struct SearchPlaceholderView: View {
    let query: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView("Search arrives later", systemImage: "magnifyingglass")
                .navigationTitle("Search")
        }
    }
}
