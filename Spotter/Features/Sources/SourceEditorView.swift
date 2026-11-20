import IPTVKit
import SpotterModels
import SwiftUI

struct SourceEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: SourceEditorModel

    init(route: SourceEditorRoute, store: SourcesStore) {
        self.init(model: SourceEditorModel(
            route: route, store: store, initialKind: InitialSourceEditorArgument.kind))
    }

    init(model: SourceEditorModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !model.isEditing {
                        SourceKindPicker(kind: $model.draft.kind)
                    }
                    switch model.draft.kind {
                    case .m3u:
                        M3UFields(url: $model.draft.m3uURL)
                        if model.xtreamSuggestion {
                            XtreamSuggestion { model.useXtreamInstead() }
                        }
                    case .xtream:
                        XtreamFields(
                            server: $model.draft.xtreamServer,
                            username: $model.draft.xtreamUsername,
                            password: $model.draft.xtreamPassword,
                            isEditing: model.isEditing)
                    }
                    TextField("Playlist name (optional)", text: $model.draft.name)
                        .accessibilityLabel("Name, optional")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let problem = model.problem {
                            Text(problem.message)
                                .foregroundStyle(.red)
                        }
                        Text("Your login is stored in this device's Keychain.")
                    }
                }

                Section {
                    GuideOverrideField(url: $model.draft.guideOverride)
                } header: {
                    Text("Advanced")
                } footer: {
                    Text("Leave empty to use the guide your provider lists.")
                }

                if model.isSubmitting {
                    Section {
                        LoadProgressView(
                            progress: model.checkProgress
                                ?? .connecting(model.draft.kind, startedAt: model.submitStart),
                            previousCount: model.previousChannelCount)
                    }
                }
            }
            .disabled(model.isSubmitting)
            .navigationTitle(model.isEditing ? "Edit Source" : "Add Source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        model.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.isEditing ? "Save" : "Add") {
                        model.startSubmit { _ in dismiss() }
                    }
                    .disabled(!model.canSubmit || model.isSubmitting)
                }
            }
        }
        .interactiveDismissDisabled(model.isSubmitting)
        .task { await model.load() }
        .onDisappear { model.cancel() }
    }
}

#if DEBUG
#Preview("Add M3U") {
    SourceEditorView(route: .add, store: PreviewData.sourcesStore())
        .preferredColorScheme(.dark)
}

#Preview("Add Xtream") {
    let model = SourceEditorModel(route: .add, store: PreviewData.sourcesStore())
    model.seedForPreview(
        draft: SourceDraft(
            kind: .xtream, xtreamServer: "example.com:8080", xtreamUsername: "user", xtreamPassword: "secret"),
        problem: nil)
    return SourceEditorView(model: model)
        .preferredColorScheme(.dark)
}

#Preview("Edit with problem") {
    let model = SourceEditorModel(route: .edit(.new()), store: PreviewData.sourcesStore())
    model.seedForPreview(
        draft: SourceDraft(
            name: "Home Xtream", kind: .xtream, xtreamServer: "example.com:8080", xtreamUsername: "user"),
        problem: .unauthorized)
    return SourceEditorView(model: model)
        .preferredColorScheme(.dark)
}
#endif
