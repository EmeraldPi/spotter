import SwiftUI

struct GamesPlaceholderView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ContentUnavailableView("Games", systemImage: "sportscourt", description: Text("The schedule arrives in the next task."))
                        .frame(height: 400)
                    Color.clear.frame(height: 1200)
                }
            }
            .navigationTitle("Games")
        }
    }
}
