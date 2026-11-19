import SwiftUI

struct SourcesPlaceholderView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("IPTV sources arrive next", systemImage: "antenna.radiowaves.left.and.right")
                .navigationTitle("Sources")
        }
    }
}
