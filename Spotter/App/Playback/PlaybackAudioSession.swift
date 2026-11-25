import AVFAudio

/// Production audio session: `.playback`, exclusive, activated only on demand.
actor PlaybackAudioSession: PlaybackAudioSessionManaging {
    /// AetherEngine docs/api.md "The audio session" (#116): tvOS declares `.longFormAudio`, iOS `.default`.
    static let routeSharingPolicy: AVAudioSession.RouteSharingPolicy = {
        #if os(tvOS)
        .longFormAudio
        #else
        .default
        #endif
    }()

    func activate() async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .moviePlayback, policy: Self.routeSharingPolicy, options: [])
        try session.setActive(true)
    }

    func deactivate() async {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
