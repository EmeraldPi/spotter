import Playback
import SwiftUI

/// Close, AirPlay, Picture in Picture, Info and Add on top; tracks, Play/Pause, Mute and Rotate (iPhone) at the bottom.
/// `PlayerView` hides the two rows after a quiet window (a tap on the video toggles them); the status overlay and
/// the AirPlay notice between the rows never hide. Starts go through the coordinator.
struct PlayerControls: View {
    let controller: PlaybackController
    let onClose: () -> Void
    let onAdd: () -> Void
    /// A control was used: the owner restarts its quiet window.
    var onInteract: () -> Void = {}
    /// The Picture in Picture binding; nil in previews and before the view has appeared.
    var pip: PlayerPiPController?
    /// Whether the two control rows are showing. The stays-local AirPlay notice between them is always shown.
    var isShown = true
    /// The player's own window scene; Rotate acts on it alone.
    var sceneID: String?
    @Environment(PlaybackCoordinator.self) private var coordinator
    @State private var showsInfo = false
    @State private var picker: PlayerTrackPickerKind?
    @Environment(\.locale) private var locale
    private let orientationLock = PlayerOrientationLock.shared

    var body: some View {
        VStack {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    PlayerControlButton(title: "Close player", systemImage: "xmark") { onInteract(); onClose() }
                    // One flexible gap after Close; the trailing group keeps its own 12 pt spacing, so the row
                    // reserves 12 pt less fixed width than a fixed gap on both sides of the Spacer.
                    Spacer(minLength: 12)
                    HStack(spacing: 12) {
                        AirPlayRoutePicker()
                            .frame(width: 44, height: 44)
                            // The system view draws no background. The sibling `.buttonStyle(.glass)` + `.circle`
                            // buttons measure about 58 pt in `docs/screenshots/player-essentials/airplay-local.png`.
                            // The glass sits on a true 58 pt layout frame around the centered 44 pt picker: as a
                            // non-layout background it ate 7 pt of each 12 pt HStack gap (owner saw the glass nearly
                            // touch its neighbors in `player-top-row-airplay.png`). The 320 pt top row already overflowed
                            // before this control grew; a full compact reflow is a follow-up.
                            .frame(width: 58, height: 58)
                            .glassEffect(.regular.interactive(), in: .circle)
                        if let pip {
                            let state = PlayerPiPButtonState.make(isPossible: pip.isPossible, isActive: pip.isActive)
                            PlayerControlButton(title: state.title, systemImage: state.systemImage, value: state.value) {
                                onInteract()
                                pip.toggle()
                            }
                            .disabled(!state.isEnabled)
                            .accessibilityIdentifier(state.identifier)
                        }
                        PlayerControlButton(title: "Stream information", systemImage: "info.circle") { onInteract(); showsInfo = true }
                        PlayerControlButton(title: "Add to Multiview", systemImage: "plus.rectangle.on.rectangle") {
                            onInteract()
                            onAdd()
                        }
                    }
                }
                // Icon-only buttons: capping their scale keeps five of them on one row of a phone. The title and the
                // AirPlay notice are text and keep scaling.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                // On its own line: five 44-point-plus controls leave a title no room beside them at phone width.
                Text(controller.currentCandidate.channel.name)
                    .font(.headline)
                    .lineLimit(2)
                    .foregroundStyle(.white)
            }
            .rowVisibility(isShown)
            Spacer()
            // Structural, not an offset: the notice sits directly above the bottom row at any text size.
            PlayerAirPlayNotice(controller: controller)
            PlayerControlRowLayout {
                if !controller.subtitleTracks.isEmpty {
                    PlayerControlButton(
                        title: "Subtitles", systemImage: "captions.bubble",
                        value: PlayerTrackPickerRows.selectedTitle(
                            PlayerTrackPickerRows.subtitles(
                                controller.subtitleTracks, selected: controller.selectedSubtitleID, locale: locale))
                    ) {
                        onInteract()
                        picker = .subtitles
                    }
                }
                if !controller.audioTracks.isEmpty {
                    PlayerControlButton(
                        title: "Audio tracks", systemImage: "waveform",
                        value: PlayerTrackPickerRows.selectedTitle(
                            PlayerTrackPickerRows.audio(
                                controller.audioTracks, selected: controller.selectedAudioID,
                                canSelect: controller.canSelectAudio, locale: locale))
                    ) {
                        onInteract()
                        picker = .audio
                    }
                }
                PlayerControlButton(
                    title: controller.wantsToPlay ? "Pause" : "Play",
                    systemImage: controller.wantsToPlay ? "pause.fill" : "play.fill",
                    value: controller.wantsToPlay ? "Playing" : "Paused"
                ) {
                    onInteract()
                    let id = controller.id
                    let play = !controller.wantsToPlay
                    coordinator.requestPlaying(singleID: id, playing: play)
                }
                PlayerControlButton(
                    title: controller.isMuted ? "Unmute" : "Mute",
                    systemImage: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    value: controller.isMuted ? "Muted" : "Sound on"
                ) {
                    onInteract()
                    controller.setVolume(controller.isMuted ? 1 : 0)
                }
                // iPhone only: iPad ignores the request under Stage Manager and split view.
                if orientationLock.offersRotate {
                    let rotation = PlayerControlLabels.rotation(isLandscape: orientationLock.isLandscape(in: sceneID))
                    PlayerControlButton(title: rotation.title, systemImage: rotation.systemImage, value: rotation.value) {
                        onInteract()
                        orientationLock.toggle(
                            playerID: controller.id, currentPlayerID: coordinator.singlePlayer?.id, scene: sceneID)
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .rowVisibility(isShown)
        }
        .padding()
        .sheet(isPresented: $showsInfo) { StreamInfoView(candidate: controller.currentCandidate, controller: controller) }
        .sheet(item: $picker) { PlayerTrackPicker(controller: controller, kind: $0) }
    }
}

private extension View {
    /// A control row that fades and stops taking touches or VoiceOver focus while hidden.
    func rowVisibility(_ shown: Bool) -> some View {
        opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }
}
