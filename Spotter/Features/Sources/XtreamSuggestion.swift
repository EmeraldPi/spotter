import SwiftUI

/// Offered under the Playlist URL when it is an Xtream export address. Never switches on its own.
struct XtreamSuggestion: View {
    let useXtream: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This looks like an Xtream account. Use the faster live-only connection?")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Use Xtream", action: useXtream)
                .buttonStyle(.bordered)
        }
    }
}

#if DEBUG
#Preview {
    Form { XtreamSuggestion {} }
        .preferredColorScheme(.dark)
}
#endif
