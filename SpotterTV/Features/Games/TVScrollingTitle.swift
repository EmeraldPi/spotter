import SwiftUI

/// A page title that scrolls away with its content. The system navigation title stays pinned on tvOS and shows
/// through whatever scrolls under it, so pages using this hide the navigation bar.
struct TVScrollingTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.title2.bold())
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
    }
}
