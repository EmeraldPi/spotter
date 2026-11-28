import Playback
import SwiftUI

/// A medium-detent list of the engine's tracks. The selected row shows a checkmark; a disabled row is plain text,
/// not a button. Choosing a row dismisses the picker.
struct PlayerTrackPicker: View {
    let controller: PlaybackController
    let kind: PlayerTrackPickerKind
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(rows, id: \.id) { row in
                        if row.isEnabled {
                            Button { choose(row) } label: { PlayerTrackPickerRowLabel(row: row) }
                        } else {
                            PlayerTrackPickerRowLabel(row: row)
                        }
                    }
                } footer: {
                    if let footer { Text(footer) }
                }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }

    private var rows: [PlayerTrackPickerRow] {
        switch kind {
        case .subtitles:
            PlayerTrackPickerRows.subtitles(controller.subtitleTracks, selected: controller.selectedSubtitleID, locale: locale)
        case .audio:
            PlayerTrackPickerRows.audio(
                controller.audioTracks, selected: controller.selectedAudioID, canSelect: controller.canSelectAudio,
                locale: locale)
        }
    }

    private var footer: String? {
        switch kind {
        case .subtitles:
            controller.subtitleOwnership == .unavailableOffDevice
                ? "Subtitles don't show in Picture in Picture or on a TV for this stream." : nil
        case .audio:
            controller.canSelectAudio ? nil : PlayerTrackPickerRows.readOnlyAudioFooter
        }
    }

    private func choose(_ row: PlayerTrackPickerRow) {
        switch kind {
        case .subtitles: controller.selectSubtitle(id: row.id)
        case .audio: if let id = row.id { controller.selectAudio(id: id) }
        }
        dismiss()
    }
}

private struct PlayerTrackPickerRowLabel: View {
    let row: PlayerTrackPickerRow

    var body: some View {
        HStack {
            Text(row.title)
                .foregroundStyle(row.isEnabled ? .primary : .secondary)
            Spacer()
            if row.isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(row.isSelected ? .isSelected : [])
    }
}
