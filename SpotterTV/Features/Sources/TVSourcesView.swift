import SpotterModels
import SwiftUI

/// The Sources tab on tvOS: sources in stored order (the owner's 2026-11-24 decision: no reorder UI here), an Add row on
/// top, and a click on a source opens its menu: refresh / turn off / edit / delete.
struct TVSourcesView: View {
    @Environment(SourcesStore.self) private var sourcesStore

    @State private var editor: SourceEditorRoute? = InitialSourceEditorArgument.route
    /// False from the click that opens the editor until focus lands in it.
    @State private var editorHasFocus = false
    @State private var pendingDelete: Source?

    var body: some View {
        NavigationStack {
            Group {
                if sourcesStore.hasSources {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Button { editor = .add } label: {
                                Label("Add Source", systemImage: "plus")
                                    .font(.headline)
                            }
                            .buttonStyle(TVSourceRowStyle())
                            .accessibilityIdentifier("source-add")
                            if let problem = sourcesStore.libraryProblem {
                                Text(problem.message)
                                    .foregroundStyle(.red)
                                    .padding(.horizontal, 28)
                            }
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
                            }
                            Text("When several sources show the same game, Spotter lists streams from sources higher in this list first.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 28)
                        }
                        // Room for the focused row's shadow inside the scroll view's clip.
                        .padding(30)
                    }
                    .scrollIndicators(.hidden)
                } else {
                    SourcesEmptyState(problem: sourcesStore.libraryProblem) { editor = .add }
                }
            }
            // No visible title (owner): redundant with the tab. VoiceOver keeps a heading that draws nothing.
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .top) {
                Text("Sources")
                    .accessibilityAddTraits(.isHeader)
                    .frame(width: 1, height: 1)
                    .opacity(0)
                    .accessibilityHidden(false)
            }
            .fullScreenCover(item: $editor) { route in
                TVSourceEditorView(route: route, store: sourcesStore)
                    .background { TVFocusEntryReporter { editorHasFocus = true } }
            }
            // Back pressed before the editor has taken focus closes the editor, not the app.
            .background { TVBackGuard(isArmed: editor != nil && !editorHasFocus) { editor = nil } }
            .onChange(of: editor?.id) { editorHasFocus = false }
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
