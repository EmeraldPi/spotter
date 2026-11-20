import Foundation
import IPTVKit

/// The words and bar for a channel-list load in flight. Pure, so the copy is testable.
struct LoadProgressText: Equatable {
    let primary: String
    let secondary: String?
    /// 0…1 when the amount is known, nil otherwise.
    let fraction: Double?
    let isIndeterminate: Bool

    private init(primary: String, secondary: String? = nil, fraction: Double? = nil) {
        self.primary = primary
        self.secondary = secondary
        self.fraction = fraction
        isIndeterminate = fraction == nil
    }

    /// Memberwise form for tests.
    init(primary: String, secondary: String?, fraction: Double?, isIndeterminate: Bool) {
        self.primary = primary
        self.secondary = secondary
        self.fraction = fraction
        self.isIndeterminate = isIndeterminate
    }

    /// How long a connection stays quiet before the text says the provider is slow.
    private static let patience = Duration.seconds(5)

    static func make(_ progress: LoadProgress, previousCount: Int?, elapsed: Duration) -> LoadProgressText {
        switch progress.phase {
        case .connecting:
            guard elapsed >= patience else { return LoadProgressText(primary: "Connecting…") }
            let wait = clock(elapsed)
            return LoadProgressText(
                primary: progress.kind == .m3u
                    ? "Waiting for the provider to prepare the playlist… \(wait)"
                    : "Waiting for the provider… \(wait)")
        case .downloading:
            return downloading(progress, previousCount: previousCount)
        case .saving:
            return LoadProgressText(primary: "Saving \(progress.channels.formatted(.number)) channels…")
        }
    }

    private static func downloading(_ progress: LoadProgress, previousCount: Int?) -> LoadProgressText {
        let count = progress.channels.formatted(.number)
        // Byte percent is M3U-only: Xtream always reports by channel count.
        if progress.kind == .m3u, let expected = progress.bytesExpected, expected > 0 {
            let fraction = min(1.0, Double(progress.bytesReceived) / Double(expected))
            let percent = Int(fraction * 100)
            let received = progress.bytesReceived.formatted(.byteCount(style: .file))
            let total = expected.formatted(.byteCount(style: .file))
            return LoadProgressText(
                primary: "Downloading playlist… \(percent)% (\(received) of \(total))",
                secondary: "\(count) \(progress.channels == 1 ? "channel" : "channels")",
                fraction: fraction)
        }
        if let previousCount, previousCount > 0, progress.channels < previousCount {
            return LoadProgressText(
                primary: "Downloading channels… \(count)",
                secondary: "\(count) of about \(previousCount.formatted(.number))",
                fraction: min(Double(progress.channels) / Double(previousCount), 0.99))
        }
        return LoadProgressText(
            primary: "Downloading channels… \(count)",
            secondary: progress.bytesReceived.formatted(.byteCount(style: .file)))
    }

    /// `m:ss`, whole seconds.
    private static func clock(_ elapsed: Duration) -> String {
        let total = max(0, Int(elapsed.components.seconds))
        return "\(total / 60):\((total % 60).formatted(.number.precision(.integerLength(2))))"
    }
}
