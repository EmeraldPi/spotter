/// Which track list the picker sheet shows.
enum PlayerTrackPickerKind: String, Identifiable {
    case subtitles, audio

    var id: String { rawValue }
    var title: String { self == .subtitles ? "Subtitles" : "Audio" }
}
