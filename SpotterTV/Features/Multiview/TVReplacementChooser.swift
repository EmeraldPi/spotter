import Playback
import SwiftUI

/// Shown when an add finds Multiview full: pick a visible tile to replace, or cancel. Presented from the root, or from the
/// full-screen player (the shared `MultiviewPresentation.admission` picks exactly one presenter). The incoming single
/// player, if any, keeps playing until a choice is confirmed. Menu on the remote cancels only this addition. Cancel is the
/// last row, so it is reachable by construction; focus starts on the first Replace / Add button.
struct TVReplacementChooser: View {
    let addition: MultiviewAddition
    @Environment(PlaybackCoordinator.self) private var coordinator
    @FocusState private var focusedRow: Int?

    var body: some View {
        let session = coordinator.multiview
        let visible = session.visibleTileIDs.compactMap { session.tile(id: $0) }
        let isFull = session.tiles.count >= session.visibleLimit
        NavigationStack {
            List {
                Section {
                    Text("Incoming: \(addition.request.queue.current.channel.name)")
                        .font(.headline)
                    if isFull {
                        Text("Multiview is full (\(session.visibleLimit) streams). Choose one to replace.")
                    } else {
                        Text("There is room again, so this stream can simply be added.")
                    }
                }
                Section(isFull ? "Replace" : "Add") {
                    if isFull {
                        ForEach(Array(visible.enumerated()), id: \.element.id) { index, tile in
                            Button {
                                confirm(tileID: tile.id)
                            } label: {
                                Label(tile.controller.currentCandidate.channel.name, systemImage: "arrow.left.arrow.right")
                            }
                            .focused($focusedRow, equals: index)
                            .accessibilityIdentifier("replace-choice.\(index)")
                        }
                    } else {
                        Button("Add to Multiview", systemImage: "plus") { confirm(tileID: nil) }
                            .focused($focusedRow, equals: 0)
                            .accessibilityIdentifier("replace-choice.add")
                    }
                }
                Section {
                    Button("Cancel") { coordinator.cancelAddition(id: addition.id) }
                        .accessibilityIdentifier("chooser-cancel")
                }
            }
            .navigationTitle(isFull ? "Multiview Is Full" : "Add to Multiview")
            .defaultFocus($focusedRow, 0)
            .onAppear { focusedRow = 0 }
        }
    }

    private func confirm(tileID: UUID?) {
        let id = addition.id
        Task {
            if let tileID {
                await coordinator.confirmReplacement(additionID: id, tileID: tileID)
            } else {
                await coordinator.confirmAddition(additionID: id)
            }
        }
    }
}
