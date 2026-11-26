import SwiftUI

/// Temporary placeholder for destinations not yet ported (deleted when the last one lands).
struct TVPendingTabView: View {
    let title: String

    var body: some View {
        ContentUnavailableView(title, systemImage: "tv", description: Text("Coming in this phase."))
    }
}
