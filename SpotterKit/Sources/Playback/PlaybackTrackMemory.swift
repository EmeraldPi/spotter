import SpotterModels

/// Remembers the viewer's last audio and subtitle picks for ONE candidate so a reload (recovery, foreground
/// return) can put them back. A pick is restored only against an authoritative list, only for the same candidate,
/// and only when the track still matches by id and language (audio also by channels and codec).
public struct PlaybackTrackMemory: Sendable {
    public enum Choice: Equatable, Sendable {
        case off
        case track(id: Int, language: String?, codec: String?, channels: Int)
    }

    public enum Resolution: Equatable, Sendable {
        case waiting, applied(Int?), rejected, superseded
    }

    /// How long a pick may wait for the engine to report it before the engine's own selection is shown again.
    public static let ackTimeout: Duration = .seconds(3)

    private struct Entry {
        let choice: Choice
        let candidate: ChannelID
    }

    private var subtitle: Entry?
    private var audio: Entry?

    public init() {}

    private func entry(_ kind: PlaybackTrackKind) -> Entry? { kind == .audio ? audio : subtitle }

    private mutating func set(_ entry: Entry?, _ kind: PlaybackTrackKind) {
        if kind == .audio { audio = entry } else { subtitle = entry }
    }

    /// A new pick replaces any earlier memory for that kind. Returns `.superseded` when something was replaced,
    /// nil when there was nothing.
    @discardableResult
    public mutating func remember(_ choice: Choice, kind: PlaybackTrackKind, candidate: ChannelID) -> Resolution? {
        let replaced = entry(kind) != nil
        set(Entry(choice: choice, candidate: candidate), kind)
        return replaced ? .superseded : nil
    }

    /// The viewer moved to another candidate: nothing remembered belongs to it.
    public mutating func candidateChanged(to _: ChannelID) {
        subtitle = nil
        audio = nil
    }

    public mutating func resolve(
        kind: PlaybackTrackKind, tracks: [PlaybackTrack], authoritative: Bool, candidate: ChannelID
    ) -> (resolution: Resolution, apply: Choice?) {
        // No memory means it was replaced or cleared (new pick, rejection, candidate change): nothing to restore.
        guard let entry = entry(kind) else { return (.superseded, nil) }
        guard entry.candidate == candidate else {
            set(nil, kind)
            return (.rejected, nil)
        }
        guard authoritative || !tracks.isEmpty else { return (.waiting, nil) }
        switch entry.choice {
        case .off:
            return (.applied(nil), .off)
        case .track(let id, let language, let codec, let channels):
            let match = tracks.first { track in
                track.id == id && track.language == language
                    && (kind == .subtitle || (track.channels == channels && track.codec == codec))
            }
            // The choice stays after a match, so every later reload of this candidate restores it again; only a
            // rejection, a new pick or a candidate change clears it.
            guard let match else {
                set(nil, kind)
                return (.rejected, nil)
            }
            return (.applied(match.id), entry.choice)
        }
    }
}
