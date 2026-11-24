import SwiftUI

/// Temporary placeholder for tabs not yet ported (deleted when the last tab lands).
struct TVPendingTabView: View {
    let title: String

    var body: some View {
        ContentUnavailableView(title, systemImage: "tv", description: Text("Coming in this phase."))
    }
}
