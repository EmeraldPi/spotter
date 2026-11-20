import IPTVKit
import SpotterModels
import SwiftUI

/// What a channel-list load is doing right now. Stateless: elapsed time comes from `progress.startedAt`,
/// so scrolling or cell reuse never restarts the clock.
struct LoadProgressView: View {
    let progress: LoadProgress
    let previousCount: Int?

    var body: some View {
        if progress.phase == .connecting {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                content(elapsed: ContinuousClock.now - progress.startedAt)
                    .id(context.date)
            }
        } else {
            content(elapsed: ContinuousClock.now - progress.startedAt)
        }
    }

    private func content(elapsed: Duration) -> some View {
        let text = LoadProgressText.make(progress, previousCount: previousCount, elapsed: elapsed)
        return VStack(alignment: .leading, spacing: 4) {
            Text(text.primary)
                .font(.footnote)
            if let secondary = text.secondary {
                Text(secondary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let fraction = text.fraction {
                ProgressView(value: fraction)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.primary)
        .accessibilityValue(text.secondary ?? "")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

#if DEBUG
private extension LoadProgress {
    static func sample(
        _ phase: Phase, kind: SourceKind, channels: Int = 0, received: Int64 = 0, expected: Int64? = nil,
        secondsAgo: Int = 1
    ) -> LoadProgress {
        LoadProgress(
            phase: phase, kind: kind, channels: channels, bytesReceived: received, bytesExpected: expected,
            startedAt: .now - .seconds(secondsAgo))
    }
}

/// The five states side by side; also what `-SpotterProgressDemo` shows.
struct LoadProgressGallery: View {
    var body: some View {
        List {
            Section("Connecting") {
                LoadProgressView(progress: .sample(.connecting, kind: .m3u), previousCount: nil)
            }
            Section("Waiting for provider") {
                LoadProgressView(progress: .sample(.connecting, kind: .m3u, secondsAgo: 42), previousCount: nil)
            }
            Section("Xtream downloading") {
                LoadProgressView(
                    progress: .sample(.downloading, kind: .xtream, channels: 27_412, received: 9_400_000),
                    previousCount: 55_300)
            }
            Section("M3U percent") {
                LoadProgressView(
                    progress: .sample(
                        .downloading, kind: .m3u, channels: 16_187, received: 52_000_000, expected: 430_000_000),
                    previousCount: nil)
            }
            Section("Saving") {
                LoadProgressView(progress: .sample(.saving, kind: .xtream, channels: 55_299), previousCount: 55_300)
            }
        }
    }
}

#Preview("Progress – connecting") {
    LoadProgressView(progress: .sample(.connecting, kind: .m3u), previousCount: nil)
        .padding().preferredColorScheme(.dark)
}

#Preview("Progress – Xtream downloading") {
    LoadProgressView(
        progress: .sample(.downloading, kind: .xtream, channels: 27_412, received: 9_400_000), previousCount: 55_300)
        .padding().preferredColorScheme(.dark)
}

#Preview("Progress – M3U percent") {
    LoadProgressView(
        progress: .sample(.downloading, kind: .m3u, channels: 16_187, received: 52_000_000, expected: 430_000_000),
        previousCount: nil)
        .padding().preferredColorScheme(.dark)
}

#Preview("Progress – refresh bar") {
    LoadProgressView(
        progress: .sample(.downloading, kind: .xtream, channels: 40_000, received: 12_000_000), previousCount: 55_300)
        .padding().preferredColorScheme(.dark)
}

#Preview("Progress – saving") {
    LoadProgressView(progress: .sample(.saving, kind: .xtream, channels: 55_299), previousCount: 55_300)
        .padding().preferredColorScheme(.dark)
}

#Preview("Progress – gallery") {
    LoadProgressGallery().preferredColorScheme(.dark)
}
#endif
