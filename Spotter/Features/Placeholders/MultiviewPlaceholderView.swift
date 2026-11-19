import SwiftUI

struct MultiviewPlaceholderView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Multiview arrives with playback", systemImage: "rectangle.split.2x2")
                .navigationTitle("Multiview")
        }
    }
}
