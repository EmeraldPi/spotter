import SwiftUI

struct MultiviewEmptyState: View {
    @Environment(\.openTab) private var openTab

    var body: some View {
        ContentUnavailableView {
            Label("No streams in Multiview", systemImage: "rectangle.split.2x2")
        } description: {
            Text("Add streams with the + button on a game page.")
        } actions: {
            Button("Browse Games") { openTab(.games) }
                .buttonStyle(.borderedProminent)
        }
    }
}
