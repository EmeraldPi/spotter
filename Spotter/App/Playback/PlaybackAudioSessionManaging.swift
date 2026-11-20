/// The blocking half of audio-session ownership, kept off the main actor.
protocol PlaybackAudioSessionManaging: Sendable {
    func activate() async throws
    func deactivate() async
}
