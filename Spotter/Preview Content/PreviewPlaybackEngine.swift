#if DEBUG
import Foundation
import Playback

/// A demo engine: touches no network, audio session or AetherEngine. Its behavior is scripted per scenario.
@MainActor
final class PreviewPlaybackEngine: PlaybackEngineDriving {
    enum Behavior {
        case plays
        /// Fails with a transient problem so the controller shows "Reconnecting…".
        case reconnects
        case fails(PlaybackProblem)
        /// Plays with two subtitle and two audio tracks plus media facts; picks round-trip through the lists.
        case withTracks
        /// Plays while an AirPlay receiver holds the sound and the picture stays here.
        case airPlayLocal
        /// The picture can move; the automatic move clears the flags, as the real engine does after its reload.
        case airPlayMovable
    }

    var onEvent: (@MainActor (UUID, PlaybackEngineEvent) -> Void)?
    var volume: Float = 1
    private let behavior: Behavior
    private var attemptID: UUID?
    /// The receiver-video choice, staged like the production adapter so a setter before the load still counts.
    private var receiverShowsVideo = false
    private var subtitles: [PlaybackTrack] = []
    private var audio: [PlaybackTrack] = []

    init(behavior: Behavior = .plays) { self.behavior = behavior }

    func load(_ candidate: PlaybackCandidate, role: PlaybackOutputRole, autoplay: Bool, attemptID: UUID) async throws {
        self.attemptID = attemptID
        switch behavior {
        case .plays: onEvent?(attemptID, .status(autoplay ? .playing : .paused))
        case .withTracks:
            onEvent?(attemptID, .status(autoplay ? .playing : .paused))
            publishTracks(attemptID: attemptID, subtitleID: nil, audioID: 1)
        case .airPlayLocal:
            onEvent?(attemptID, .status(autoplay ? .playing : .paused))
            onEvent?(attemptID, .airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: false)))
        case .airPlayMovable:
            onEvent?(attemptID, .status(autoplay ? .playing : .paused))
            if receiverShowsVideo {
                // The staged choice survived the reload: the receiver still shows the video, so the centered
                // on-receiver message stays up.
                onEvent?(attemptID, .airPlay(.none))
                onEvent?(attemptID, .externalVideo(true))
            } else {
                onEvent?(attemptID, .airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)))
            }
        case .reconnects: throw PlaybackProblem.unavailable
        case .fails(let problem): throw problem
        }
    }

    func setAirPlayReceiverShowsVideo(_ shows: Bool) {
        guard case .airPlayMovable = behavior else { return }
        receiverShowsVideo = shows
        guard shows, let attemptID else { return }
        onEvent?(attemptID, .airPlay(.none))
        onEvent?(attemptID, .externalVideo(true))
    }

    func selectSubtitleTrack(id: Int?) {
        guard case .withTracks = behavior, let attemptID else { return }
        onEvent?(attemptID, .subtitleTracks(subtitles, selectedID: id))
    }

    func selectAudioTrack(id: Int) {
        guard case .withTracks = behavior, let attemptID else { return }
        onEvent?(attemptID, .audioTracks(audio, selectedID: id))
    }

    private func publishTracks(attemptID: UUID, subtitleID: Int?, audioID: Int?) {
        subtitles = [
            PlaybackTrack(
                id: 3, language: "eng", codec: "subrip", channels: 0, isDefault: false, isForced: false,
                isHearingImpaired: false, isNativelyRendered: false),
            PlaybackTrack(
                id: 4, language: "fra", codec: "subrip", channels: 0, isDefault: false, isForced: false,
                isHearingImpaired: false, isNativelyRendered: false),
        ]
        audio = [
            PlaybackTrack(
                id: 1, language: "eng", codec: "eac3", channels: 6, isDefault: true, isForced: false,
                isHearingImpaired: false, isNativelyRendered: false),
            PlaybackTrack(
                id: 2, language: nil, codec: "ac3", channels: 2, isDefault: false, isForced: false,
                isHearingImpaired: false, isNativelyRendered: false),
        ]
        // Facts first, like the production adapter: the route belongs to the lists that follow.
        onEvent?(attemptID, .mediaFacts(PlaybackMediaFacts(
            videoCodec: "h264", codedWidth: 1920, codedHeight: 1080, pixelAspectRatio: 1, presentedFormat: .sdr,
            sourceFormat: .sdr, audioDecoderLabel: "libavcodec AC3 → CoreAudio", audioDelivery: .decoded,
            route: .loopback)))
        onEvent?(attemptID, .subtitleTracks(subtitles, selectedID: subtitleID))
        onEvent?(attemptID, .audioTracks(audio, selectedID: audioID))
    }

    func retryLiveSourceRecovery() -> Bool { false }
    func play() {}
    func pause() {}
    func stop() {}
}
#endif
