import SpotterModels
import SwiftUI

struct SourcesView: View {
    @Environment(SourcesStore.self) private var sourcesStore

    @State private var editor: SourceEditorRoute? = InitialSourceEditorArgument.route
    @State private var pendingDelete: Source?

    var body: some View {
        NavigationStack {
            Group {
                if sourcesStore.hasSources {
                    List {
                        if let problem = sourcesStore.libraryProblem {
                            Section {
                                Text(problem.message)
                                    .foregroundStyle(.red)
                            }
                        }
                        Section {
                            ForEach(sourcesStore.sources) { source in
                                SourceRow(
                                    source: source,
                                    status: sourcesStore.statuses[source.id] ?? .empty,
                                    isRefreshing: sourcesStore.refreshing.contains(source.id),
                                    progress: sourcesStore.refreshProgress[source.id],
                                    previousCount: sourcesStore.previousChannelCount(for: source.id),
                                    onEdit: { editor = .edit(source.id) },
                                    onRefresh: { refresh(source) },
                                    onToggle: { toggle(source) },
                                    onDelete: { pendingDelete = source }
                                )
                                .swipeActions(edge: .trailing) {
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        pendingDelete = source
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    if source.isEnabled {
                                        Button("Refresh", systemImage: "arrow.clockwise") { refresh(source) }
                                            .tint(.blue)
                                    }
                                }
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
                            .onMove { offsets, destination in
                                Task { await sourcesStore.move(fromOffsets: offsets, toOffset: destination) }
                            }
                        } footer: {
                            Text("When several sources show the same game, Spotter lists streams from sources higher in this list first.")
                        }
                    }
                    .refreshable { await refreshAll() }
                } else {
                    SourcesEmptyState(problem: sourcesStore.libraryProblem) { editor = .add }
                }
            }
            .navigationTitle("Sources")
            .toolbar {
                if sourcesStore.hasSources {
                    ToolbarItem(placement: .topBarLeading) {
                        EditButton()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Source", systemImage: "plus") { editor = .add }
                }
            }
            .sheet(item: $editor) { route in
                SourceEditorView(route: route, store: sourcesStore)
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

    private func refreshAll() async {
        for source in sourcesStore.sources where source.isEnabled {
            await sourcesStore.refresh(source.id, force: true)
        }
    }
}

#if DEBUG
#Preview("Sources – empty") {
    SourcesView()
        .environment(PreviewData.sourcesStore())
        .preferredColorScheme(.dark)
}

#Preview("Sources – several") {
    let (sources, statuses, refreshing) = PreviewData.sampleSources
    SourcesView()
        .environment(PreviewData.sourcesStore(sources: sources, statuses: statuses, refreshing: refreshing))
        .preferredColorScheme(.dark)
}
#endif
