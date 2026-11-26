import IPTVKit
import SpotterModels
import SwiftUI

/// Add / edit a source with the tvOS keyboard. Add and Cancel are the last section's rows (toolbar items in a tvOS sheet
/// are unverified, 7C D6); Cancel stays enabled while a check runs, and Menu is blocked only while submitting.
struct TVSourceEditorView: View {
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
                        TVChoiceButtons(
                            title: "Type", options: [SourceKind.m3u, .xtream],
                            label: { $0 == .m3u ? "M3U Playlist" : "Xtream Codes" },
                            selection: $model.draft.kind)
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
                .disabled(model.isSubmitting)

                Section {
                    GuideOverrideField(url: $model.draft.guideOverride)
                } header: {
                    Text("Advanced")
                } footer: {
                    Text("Leave empty to use the guide your provider lists.")
                }
                .disabled(model.isSubmitting)

                if model.isSubmitting {
                    Section {
                        LoadProgressView(
                            progress: model.checkProgress
                                ?? .connecting(model.draft.kind, startedAt: model.submitStart),
                            previousCount: model.previousChannelCount)
                    }
                }

                Section {
                    Button(model.isEditing ? "Save" : "Add") {
                        model.startSubmit { _ in dismiss() }
                    }
                    .disabled(!model.canSubmit || model.isSubmitting)
                    .accessibilityIdentifier("source-editor-add")
                    Button("Cancel") {
                        model.cancel()
                        dismiss()
                    }
                    .accessibilityIdentifier("source-editor-cancel")
                }
            }
            .navigationTitle(model.isEditing ? "Edit Source" : "Add Source")
        }
        .interactiveDismissDisabled(model.isSubmitting)
        .task { await model.load() }
        .onDisappear { model.cancel() }
    }
}
