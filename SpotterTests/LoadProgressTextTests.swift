import IPTVKit
import SpotterModels
import Testing
@testable import Spotter

struct LoadProgressTextTests {
    private let start = ContinuousClock.now

    private func progress(
        _ phase: LoadProgress.Phase, kind: SourceKind = .m3u, channels: Int = 0, received: Int64 = 0,
        expected: Int64? = nil
    ) -> LoadProgress {
        LoadProgress(
            phase: phase, kind: kind, channels: channels, bytesReceived: received, bytesExpected: expected,
            startedAt: start)
    }

    @Test func connectingIsIndeterminateAtFirst() {
        let text = LoadProgressText.make(progress(.connecting), previousCount: nil, elapsed: .seconds(4))
        #expect(text == LoadProgressText(primary: "Connecting…", secondary: nil, fraction: nil, isIndeterminate: true))
    }

    @Test func connectingM3UAfterFiveSeconds() {
        let text = LoadProgressText.make(progress(.connecting), previousCount: nil, elapsed: .seconds(42))
        #expect(text.primary == "Waiting for the provider to prepare the playlist… 0:42")
        #expect(text.secondary == nil)
        #expect(text.fraction == nil)
        #expect(text.isIndeterminate)
    }

    @Test func connectingXtreamAfterFiveSeconds() {
        let text = LoadProgressText.make(progress(.connecting, kind: .xtream), previousCount: nil, elapsed: .seconds(5))
        #expect(text.primary == "Waiting for the provider… 0:05")
    }

    @Test func elapsedFormatsMinutesAndTwoDigitSeconds() {
        let text = LoadProgressText.make(progress(.connecting), previousCount: nil, elapsed: .seconds(725))
        #expect(text.primary == "Waiting for the provider to prepare the playlist… 12:05")
    }

    @Test func downloadingWithKnownSize() {
        let text = LoadProgressText.make(
            progress(.downloading, channels: 16_187, received: 52_000_000, expected: 430_000_000),
            previousCount: 55_300, elapsed: .seconds(30))
        #expect(text.primary == "Downloading playlist… 12% (52 MB of 430 MB)")
        #expect(text.secondary == "16,187 channels")
        #expect(text.fraction == 52.0 / 430.0)
        #expect(!text.isIndeterminate)
    }

    @Test func fractionNeverExceedsOne() {
        let text = LoadProgressText.make(
            progress(.downloading, channels: 3, received: 500, expected: 400), previousCount: nil, elapsed: .seconds(1))
        #expect(text.fraction == 1.0)
        #expect(text.primary.contains("100%"))
    }

    @Test func downloadingAgainstPreviousCount() {
        let text = LoadProgressText.make(
            progress(.downloading, kind: .xtream, channels: 27_412, received: 9_400_000), previousCount: 55_300,
            elapsed: .seconds(9))
        #expect(text.primary == "Downloading channels… 27,412")
        #expect(text.secondary == "27,412 of about 55,300")
        #expect(text.fraction == 27_412.0 / 55_300.0)
        #expect(!text.isIndeterminate)
    }

    @Test func downloadingWithoutAnyEstimate() {
        let text = LoadProgressText.make(
            progress(.downloading, kind: .xtream, channels: 27_412, received: 9_400_000), previousCount: nil,
            elapsed: .seconds(9))
        #expect(text.primary == "Downloading channels… 27,412")
        #expect(text.secondary == "9.4 MB")
        #expect(text.fraction == nil)
        #expect(text.isIndeterminate)
    }

    @Test func previousCountCapsAtNinetyNinePercent() {
        let text = LoadProgressText.make(
            progress(.downloading, channels: 999, received: 1_000), previousCount: 1_000, elapsed: .seconds(1))
        #expect(text.fraction == 0.99)
    }

    @Test func atOrPastPreviousCountIsIndeterminate() {
        let equal = LoadProgressText.make(
            progress(.downloading, channels: 1_000, received: 1_000), previousCount: 1_000, elapsed: .seconds(1))
        #expect(equal.fraction == nil)
        #expect(equal.isIndeterminate)
        #expect(equal.secondary == 1_000.formatted(.byteCount(style: .file)))
        let past = LoadProgressText.make(
            progress(.downloading, channels: 55_000, received: 1_000), previousCount: 1_000, elapsed: .seconds(1))
        #expect(past.fraction == nil)
        #expect(past.isIndeterminate)
    }

    @Test func savingShowsCount() {
        let text = LoadProgressText.make(progress(.saving, channels: 55_299), previousCount: 55_300, elapsed: .seconds(90))
        #expect(text == LoadProgressText(primary: "Saving 55,299 channels…", secondary: nil, fraction: nil, isIndeterminate: true))
    }
    @Test func xtreamIgnoresBytesExpected() {
        let progress = LoadProgress(
            phase: .downloading, kind: .xtream, channels: 27_412, bytesReceived: 9_400_000, bytesExpected: 20_000_000,
            startedAt: .now)
        let text = LoadProgressText.make(progress, previousCount: 55_300, elapsed: .seconds(9))
        #expect(text.primary == "Downloading channels… 27,412")
        #expect(text.secondary == "27,412 of about 55,300")
        let bare = LoadProgressText.make(progress, previousCount: nil, elapsed: .seconds(9))
        #expect(bare.primary == "Downloading channels… 27,412")
        #expect(bare.secondary == "9.4 MB")
        #expect(bare.fraction == nil)
    }
}
