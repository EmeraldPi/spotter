import Foundation
import Observation
import SpotterModels

/// State for the add / edit source sheet. Persistence and address validation live in `SourcesStore`.
@MainActor
@Observable
final class SourceEditorModel {
    var draft = SourceDraft()
    private(set) var isSubmitting = false
    private(set) var problem: SourceProblem?

    let route: SourceEditorRoute
    private let store: SourcesStore

    init(route: SourceEditorRoute, store: SourcesStore) {
        self.route = route
        self.store = store
    }

    var isEditing: Bool {
        if case .edit = route { true } else { false }
    }

    /// Required fields are filled. Whether the addresses are valid is the store's call.
    var canSubmit: Bool {
        guard !isSubmitting else { return false }
        switch draft.kind {
        case .m3u:
            return !draft.m3uURL.isBlank
        case .xtream:
            return !draft.xtreamServer.isBlank && !draft.xtreamUsername.isBlank
                && (isEditing || !draft.xtreamPassword.isEmpty)
        }
    }

    /// The name used when the Name field is left empty.
    var defaultName: String {
        switch draft.kind {
        case .m3u:
            return "M3U Playlist"
        case .xtream:
            let entry = draft.xtreamServer.trimmingCharacters(in: .whitespacesAndNewlines)
            let withScheme = entry.contains("://") ? entry : "http://\(entry)"
            return URL(string: withScheme)?.host() ?? "Xtream"
        }
    }

    /// Loads the stored fields when editing. The password stays blank.
    func load() async {
        guard case .edit(let id) = route, let stored = await store.draft(for: id) else { return }
        draft = stored
    }

    /// Saves the source. `true` means the sheet should close; otherwise `problem` explains why not.
    func submit() async -> Bool {
        guard canSubmit else { return false }
        isSubmitting = true
        problem = nil
        defer { isSubmitting = false }

        var toSave = draft
        if toSave.name.isBlank { toSave.name = defaultName }
        do {
            switch route {
            case .add: _ = try await store.add(toSave)
            case .edit(let id): try await store.update(id, with: toSave)
            }
            return true
        } catch let error as SourceProblem {
            problem = error
        } catch {
            problem = .storage
        }
        return false
    }

    #if DEBUG
    /// Previews only.
    func seedForPreview(draft: SourceDraft, problem: SourceProblem?) {
        self.draft = draft
        self.problem = problem
    }
    #endif
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
