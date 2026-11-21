import Playback
import SwiftUI

/// Shown when an add finds Multiview full: pick a visible tile to replace, or cancel. The incoming single player
/// (if any) keeps playing until a choice is confirmed.
struct MultiviewReplacementChooser: View {
    let addition: MultiviewAddition
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        let session = coordinator.multiview
        let visible = session.visibleTileIDs.compactMap { session.tile(id: $0) }
        let hiddenCount = session.tiles.count - visible.count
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
                    if hiddenCount > 0 {
                        Text("\(hiddenCount) more stream\(hiddenCount == 1 ? "" : "s") stay saved and show when you rotate.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section(isFull ? "Replace" : "Add") {
                    if isFull {
                        ForEach(visible) { tile in
                            Button {
                                confirm(tileID: tile.id)
                            } label: {
                                Label(tile.controller.currentCandidate.channel.name, systemImage: "arrow.left.arrow.right")
                            }
                        }
                    } else {
                        Button("Add to Multiview", systemImage: "plus") { confirm(tileID: nil) }
                    }
                }
            }
            .navigationTitle(isFull ? "Multiview Is Full" : "Add to Multiview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { coordinator.cancelAddition(id: addition.id) }
                }
            }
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
