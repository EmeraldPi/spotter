import Playback
import SwiftUI

/// Close, Info and Add on top; Play/Pause, Mute, the track menus (when the
/// stream reports tracks) and (when a successor exists and the stream has not failed) Try next at
/// the bottom. Purely presentational state: the stream-information sheet lives on the stable `TVPlayerView`, so the sheet
/// outlives this subtree when the chrome fades. Starts and next-stream go through the coordinator by controller ID.
struct TVPlayerControls: View {
    enum Control: Hashable {
        case close, info, add, playPause, mute, subtitles, audio, tryNext

        var opensMenu: Bool { self == .subtitles || self == .audio }
    }

    let controller: PlaybackController
    var focus: FocusState<Control?>.Binding
    let onClose: () -> Void
    let onShowInfo: () -> Void
    let onAdd: () -> Void
    /// A track was picked: the owner restarts its normal quiet window.
    let onPick: () -> Void
    @Environment(PlaybackCoordinator.self) private var coordinator
    @Environment(\.locale) private var locale
    @Namespace private var focusScope

    var body: some View {
        VStack {
            HStack(spacing: 24) {
                PlayerControlButton(title: "Close player", systemImage: "xmark", action: onClose)
                    .focused(focus, equals: .close)
                Text(controller.currentCandidate.channel.name)
                    .font(.title3.bold())
                    .lineLimit(1)
                    .foregroundStyle(.white)
                Spacer()
                PlayerControlButton(title: "Stream information", systemImage: "info.circle", action: onShowInfo)
                    .focused(focus, equals: .info)
                PlayerControlButton(title: "Add to Multiview", systemImage: "plus.rectangle.on.rectangle", action: onAdd)
                    .focused(focus, equals: .add)
            }
            // A full-width section, so Up from the bottom row reaches the corner buttons (their frames don't overlap it).
            .focusSection()
            Spacer()
            HStack(spacing: 32) {
                PlayerControlButton(
                    title: controller.wantsToPlay ? "Pause" : "Play",
                    systemImage: controller.wantsToPlay ? "pause.fill" : "play.fill",
                    value: controller.wantsToPlay ? "Playing" : "Paused"
                ) {
                    let id = controller.id
                    let play = !controller.wantsToPlay
                    Task { await coordinator.setPlaying(singleID: id, playing: play) }
                }
                .focused(focus, equals: .playPause)
                .prefersDefaultFocus(true, in: focusScope)
                PlayerControlButton(
                    title: controller.isMuted ? "Unmute" : "Mute",
                    systemImage: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    value: controller.isMuted ? "Muted" : "Sound on"
                ) {
                    controller.setVolume(controller.isMuted ? 1 : 0)
                }
                .focused(focus, equals: .mute)
                if !controller.subtitleTracks.isEmpty {
                    TVTrackMenu(
                        title: "Subtitles", systemImage: "captions.bubble",
                        rows: PlayerTrackPickerRows.subtitles(
                            controller.subtitleTracks, selected: controller.selectedSubtitleID, locale: locale)
                    ) {
                        controller.selectSubtitle(id: $0)
                        onPick()
                    }
                    .focused(focus, equals: .subtitles)
                }
                // Hidden when the stream's own player chooses the audio: a menu with nothing to pick is a dead end.
                if !controller.audioTracks.isEmpty && controller.canSelectAudio {
                    TVTrackMenu(
                        title: "Audio tracks", systemImage: "waveform",
                        rows: PlayerTrackPickerRows.audio(
                            controller.audioTracks, selected: controller.selectedAudioID, canSelect: true, locale: locale)
                    ) {
                        if let id = $0 { controller.selectAudio(id: id) }
                        onPick()
                    }
                    .focused(focus, equals: .audio)
                }
                // On failure the status overlay owns Retry / Try next stream, so the label is never offered twice.
                if controller.hasNextStream && controller.status != .failed {
                    Button("Try next stream", systemImage: "forward.end") {
                        let id = controller.id
                        Task { await coordinator.tryNext(singleID: id) }
                    }
                    .buttonStyle(.glass)
                    .focused(focus, equals: .tryNext)
                }
            }
            .frame(maxWidth: .infinity)
            .focusSection()
        }
        .padding(60)
        // The cover gives focus to nothing by itself (the root is not focusable while controls are shown), so the
        // controls prefer Play/Pause in their own scope.
        .focusScope(focusScope)
        .onAppear { focus.wrappedValue = .playPause }
    }
}
