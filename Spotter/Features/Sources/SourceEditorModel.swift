import Foundation
import IPTVKit
import Observation
import SpotterModels

/// State for the add / edit source sheet. Persistence and address validation live in `SourcesStore`.
@MainActor
@Observable
final class SourceEditorModel {
    var draft = SourceDraft() {
        didSet { if draft != oldValue { problem = nil } }
    }
    private(set) var isSubmitting = false
    private(set) var problem: SourceProblem?
    /// When the running submit began; the sheet counts elapsed time from here until the store reports.
    private(set) var submitStart = ContinuousClock.now

    let route: SourceEditorRoute
    private let store: SourcesStore
    @ObservationIgnored private var submitTask: Task<Void, Never>?

    init(route: SourceEditorRoute, store: SourcesStore, initialKind: SourceKind = .m3u) {
        self.route = route
        self.store = store
        draft.kind = initialKind
        // The stored non-secret fields show at once; `load()` adds the secrets. Swapping the kind after the editor is on
        // screen replaced its fields and dropped focus on tvOS.
        if case .edit(let id) = route, let source = store.sources.first(where: { $0.id == id }) {
            draft.kind = source.kind
            draft.name = source.name
            draft.xtreamServer = source.xtreamServer?.absoluteString ?? ""
            draft.xtreamUsername = source.xtreamUsername ?? ""
        }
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

    /// The store's progress while this model's submit is running.
    var checkProgress: LoadProgress? { isSubmitting ? store.checkProgress : nil }

    /// Edit mode only: how many channels the source had before this check.
    var previousChannelCount: Int? {
        guard case .edit(let id) = route else { return nil }
        return store.previousChannelCount(for: id)
    }

    /// The Playlist URL is an Xtream export address, so the faster live-only connection is available.
    var xtreamSuggestion: Bool {
        !isEditing && draft.kind == .m3u && XtreamExportURL.credentials(in: draft.m3uURL) != nil
    }

    /// Moves an Xtream export address into the Xtream fields. Only runs when the user taps the suggestion.
    func useXtreamInstead() {
        guard xtreamSuggestion, let found = XtreamExportURL.credentials(in: draft.m3uURL) else { return }
        var updated = draft
        updated.kind = .xtream
        updated.xtreamServer = found.server.absoluteString
        updated.xtreamUsername = found.username
        updated.xtreamPassword = found.password
        updated.m3uURL = ""
        draft = updated
    }

    /// Loads the stored fields when editing. The password stays blank.
    func load() async {
        guard case .edit(let id) = route, let stored = await store.draft(for: id) else { return }
        let seeded = problem
        draft = stored
        problem = seeded
    }

    /// Saves the source. `true` means the sheet should close; otherwise `problem` explains why not.
    func submit() async -> Bool {
        guard canSubmit else { return false }
        isSubmitting = true
        submitStart = .now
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
        } catch is CancellationError {
            return false
        } catch let error as SourceProblem {
            problem = error
        } catch {
            problem = .storage
        }
        return false
    }

    /// Runs `submit()` in a task the model keeps, so `cancel()` can stop it.
    func startSubmit(onFinished: @escaping (Bool) -> Void) {
        guard submitTask == nil else { return }
        submitTask = Task {
            let saved = await submit()
            submitTask = nil
            if saved { onFinished(true) }
        }
    }

    /// Stops a check in progress; nothing is saved.
    func cancel() {
        if submitTask != nil { store.cancelCheck() }
        submitTask?.cancel()
        submitTask = nil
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
