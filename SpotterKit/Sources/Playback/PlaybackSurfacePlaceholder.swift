import SwiftUI

/// Shown instead of video when no concrete engine is bound. It is visibly not video: a demo driver says so,
/// and a real stream that has not loaded yet is a plain black frame.
struct PlaybackSurfacePlaceholder: View {
    let isDemoPreview: Bool

    var body: some View {
        ZStack {
            Color.black
            if isDemoPreview {
                VStack(spacing: 8) {
                    Image(systemName: "play.rectangle")
                        .font(.largeTitle)
                    Text("Demo preview")
                        .font(.headline)
                    Text("No video is playing")
                        .font(.caption)
                }
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityElement(children: .combine)
            }
        }
    }
}
