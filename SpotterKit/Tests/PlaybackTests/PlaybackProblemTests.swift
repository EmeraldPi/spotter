import Testing
@testable import Playback

struct PlaybackProblemTests {
    private struct Case: Sendable, CustomTestStringConvertible {
        let kind: String?
        let code: Int?
        let expected: PlaybackProblem
        var testDescription: String { "\(kind ?? "nil")/\(code.map(String.init) ?? "nil") -> \(expected)" }
    }

    private static let cases: [Case] = {
        var all: [Case] = [
            Case(kind: "sourceRateLimited", code: 509, expected: .connectionLimit),
            Case(kind: "sourceRateLimited", code: 429, expected: .rateLimited),
            Case(kind: "sourceRateLimited", code: 503, expected: .rateLimited),
            Case(kind: "sourceRateLimited", code: nil, expected: .rateLimited),
            Case(kind: "sourceRateLimited", code: 200, expected: .rateLimited),
            Case(kind: "sourceRefused", code: 429, expected: .rateLimited),
            Case(kind: "sourceRefused", code: 503, expected: .rateLimited),
            Case(kind: "sourceRefused", code: 509, expected: .connectionLimit),
            Case(kind: "sourceRefused", code: 500, expected: .unavailable),
            Case(kind: "sourceRefused", code: 502, expected: .unavailable),
            Case(kind: "sourceRefused", code: 599, expected: .unavailable),
            Case(kind: "sourceRefused", code: 401, expected: .refused),
            Case(kind: "sourceRefused", code: 403, expected: .refused),
            Case(kind: "sourceRefused", code: 404, expected: .refused),
            Case(kind: "sourceRefused", code: 418, expected: .refused),
            Case(kind: "sourceRefused", code: nil, expected: .refused),
            Case(kind: "audioSessionFailed", code: nil, expected: .audioSession),
            Case(kind: "storageExhausted", code: -28, expected: .storage),
            Case(kind: "sourceCertificateRejected", code: -1202, expected: .certificateRejected),
            // Unknown and absent kinds are terminal, never transient.
            Case(kind: "someFutureKind", code: 503, expected: .unsupported),
            Case(kind: "", code: nil, expected: .unsupported),
            Case(kind: nil, code: nil, expected: .unsupported),
            Case(kind: nil, code: 509, expected: .unsupported),
        ]
        for kind in ["liveSourceUnavailable", "reloadFailed", "liveReloadNeverReady"] {
            all.append(Case(kind: kind, code: nil, expected: .unavailable))
            all.append(Case(kind: kind, code: -1001, expected: .unavailable))
        }
        for kind in [
            "sourceOpenFailed", "customSourceProbeFailed", "hlsFormatUnsupported", "hlsIngestFailed",
            "hlsPlaylistOnRawLivePath", "dolbyVisionRequiresHardware", "demuxedAudioLiveUnsupported",
            "nativeItemFailed", "noPlayableTrackWithinBudget", "masterPlaylistRejected", "vodSourceFailed",
            "softwarePipelineFailed", "audioTrackSwitchFailed", "audioBridgeProducedNoOutput", "sourceFabricatesRanges",
        ] {
            all.append(Case(kind: kind, code: nil, expected: .unsupported))
            all.append(Case(kind: kind, code: 503, expected: .unsupported))
        }
        return all
    }()

    @Test(arguments: cases)
    private func classification(_ c: Case) {
        #expect(PlaybackProblem.fromEngine(kindRawValue: c.kind, underlyingCode: c.code) == c.expected)
    }

    @Test func everyDocumentedKindIsCovered() {
        let documented = [
            "sourceOpenFailed", "sourceRefused", "customSourceProbeFailed", "hlsFormatUnsupported", "hlsIngestFailed",
            "liveSourceUnavailable", "hlsPlaylistOnRawLivePath", "dolbyVisionRequiresHardware",
            "demuxedAudioLiveUnsupported", "nativeItemFailed", "noPlayableTrackWithinBudget", "masterPlaylistRejected",
            "vodSourceFailed", "sourceRateLimited", "softwarePipelineFailed", "audioSessionFailed", "reloadFailed",
            "liveReloadNeverReady", "audioTrackSwitchFailed", "audioBridgeProducedNoOutput", "storageExhausted",
            "sourceCertificateRejected", "sourceFabricatesRanges",
        ]
        #expect(documented.count == 23)
        let covered = Set(Self.cases.compactMap(\.kind))
        for kind in documented { #expect(covered.contains(kind), "missing \(kind)") }
    }

    @Test func onlyTransientKindsAreAutomaticallyRecoverable() {
        #expect(PlaybackProblem.unavailable.isAutomaticallyRecoverable)
        for problem in [
            PlaybackProblem.sourceUnavailable, .connectionLimit, .rateLimited, .refused, .certificateRejected,
            .unsupported, .storage, .audioSession, .recoveryExhausted,
        ] {
            #expect(!problem.isAutomaticallyRecoverable)
        }
    }

    @Test(arguments: [
        (PlaybackProblem.unavailable, "This stream is temporarily unavailable."),
        (.sourceUnavailable, "This stream is no longer available from an enabled source."),
        (.connectionLimit, "Your IPTV provider's connection limit was reached. Remove another stream or wait, then retry."),
        (.rateLimited, "The provider is limiting requests. Wait before retrying."),
        (.refused, "The provider refused this stream. Check your source or try another stream."),
        (.certificateRejected, "The server's certificate couldn't be verified."),
        (.unsupported, "This stream couldn't be played in Spotter."),
        (.storage, "There isn't enough storage to play this stream. Free some space, then retry."),
        (.audioSession, "Audio couldn't be started. Try again."),
        (.recoveryExhausted, "Couldn't reconnect to this stream."),
    ])
    func fixedCopy(problem: PlaybackProblem, copy: String) {
        #expect(problem.message == copy)
    }
}
