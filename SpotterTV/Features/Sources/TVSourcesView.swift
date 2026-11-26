import SpotterModels
import SwiftUI

/// The Sources tab on tvOS: sources in stored order (the owner's 2026-11-24 decision: no reorder UI here), an Add row on
/// top, and the long-press menu for refresh / turn off / edit / delete.
struct TVSourcesView: View {
    @Environment(SourcesStore.self) private var sourcesStore

    @State private var editor: SourceEditorRoute? = InitialSourceEditorArgument.route
    @State private var pendingDelete: Source?

    var body: some View {
        NavigationStack {
            Group {
                if sourcesStore.hasSources {
                    List {
                        Section {
                            Button("Add Source", systemImage: "plus") { editor = .add }
                                .accessibilityIdentifier("source-add")
                        }
                        if let problem = sourcesStore.libraryProblem {
                            Section {
                                Text(problem.message)
                                    .foregroundStyle(.red)
                            }
                        }
                        Section {
                            ForEach(Array(sourcesStore.sources.enumerated()), id: \.element.id) { index, source in
                                TVSourceRow(
                                    source: source,
                                    status: sourcesStore.statuses[source.id] ?? .empty,
                                    isRefreshing: sourcesStore.refreshing.contains(source.id),
                                    progress: sourcesStore.refreshProgress[source.id],
                                    previousCount: sourcesStore.previousChannelCount(for: source.id),
                                    index: index,
                                    onEdit: { editor = .edit(source.id) },
                                    onRefresh: { refresh(source) },
                                    onToggle: { toggle(source) },
                                    onDelete: { pendingDelete = source }
                                )
                                .contextMenu {
                                    if source.isEnabled {
                                        Button("Refresh Now", systemImage: "arrow.clockwise") { refresh(source) }
                                    }
                                    Button(
                                        source.isEnabled ? "Turn Off" : "Turn On",
                                        systemImage: source.isEnabled ? "pause.circle" : "play.circle"
                                    ) { toggle(source) }
                                    Button("Edit", systemImage: "pencil") { editor = .edit(source.id) }
                                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = source }
                                }
                            }
                        } footer: {
                            Text("When several sources show the same game, Spotter lists streams from sources higher in this list first.")
                        }
                    }
                } else {
                    SourcesEmptyState(problem: sourcesStore.libraryProblem) { editor = .add }
                }
            }
            .navigationTitle("Sources")
            .sheet(item: $editor) { route in
                TVSourceEditorView(route: route, store: sourcesStore)
            }
            .confirmationDialog(
                pendingDelete.map { "Delete \($0.name)?" } ?? "Delete source?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { source in
                Button("Delete", role: .destructive) {
                    Task { await sourcesStore.delete(source.id) }
                }
            } message: { _ in
                Text("Its channels and guide are removed from this device.")
            }
        }
    }

    private func refresh(_ source: Source) {
        Task { await sourcesStore.refresh(source.id, force: true) }
    }

    private func toggle(_ source: Source) {
        Task { await sourcesStore.setEnabled(!source.isEnabled, id: source.id) }
    }
}
