import IPTVKit
import SpotterModels
import SwiftUI

/// Add / edit a source: a full-screen form with one centered column of labeled fields. Save and Cancel sit under the last
/// field; Cancel stays enabled while a check runs.
struct TVSourceEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var model: SourceEditorModel
    @FocusState private var firstFieldFocused: Bool

    init(route: SourceEditorRoute, store: SourcesStore) {
        self.init(model: SourceEditorModel(
            route: route, store: store, initialKind: InitialSourceEditorArgument.kind))
    }

    init(model: SourceEditorModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                Text(model.isEditing ? "Edit Source" : "Add Source")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 24)

                Group {
                    if !model.isEditing {
                        TVSourceFieldRow(label: "Type") {
                            TVChoiceButtons(
                                title: "Type", options: [SourceKind.m3u, .xtream],
                                label: { $0 == .m3u ? "M3U Playlist" : "Xtream Codes" },
                                selection: $model.draft.kind)
                        }
                    }
                    switch model.draft.kind {
                    case .m3u:
                        TVSourceFieldRow(label: "Playlist URL") {
                            TVSourceURLField(
                                title: "Playlist URL", prompt: "http://example.com/playlist.m3u",
                                text: $model.draft.m3uURL)
                                .focused($firstFieldFocused)
                        }
                        if model.xtreamSuggestion {
                            TVSourceFieldRow(label: "") {
                                XtreamSuggestion { model.useXtreamInstead() }
                            }
                        }
                    case .xtream:
                        TVSourceFieldRow(label: "Server") {
                            TVSourceURLField(
                                title: "Server", prompt: "http://example.com:8080", text: $model.draft.xtreamServer)
                                .focused($firstFieldFocused)
                        }
                        TVSourceFieldRow(label: "Username") {
                            TextField("Username", text: $model.draft.xtreamUsername, prompt: Text("Required"))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .textContentType(.username)
                                .accessibilityLabel("Username")
                                .modifier(TVSourceFieldFill())
                        }
                        TVSourceFieldRow(label: "Password") {
                            SecureField(
                                "Password", text: $model.draft.xtreamPassword,
                                prompt: Text(model.isEditing ? "Unchanged" : "Required"))
                                .textContentType(.password)
                                .accessibilityLabel("Password")
                                .modifier(TVSourceFieldFill())
                        }
                    }
                    TVSourceFieldRow(label: "Name") {
                        TextField("Name", text: $model.draft.name, prompt: Text("Optional"))
                            .accessibilityLabel("Name, optional")
                            .modifier(TVSourceFieldFill())
                    }
                    TVSourceFieldRow(label: "Guide URL") {
                        TVSourceURLField(
                            title: "Guide URL, optional", prompt: "Optional. Uses your provider's guide when empty.",
                            text: $model.draft.guideOverride)
                    }
                }
                .disabled(model.isSubmitting)

                TVSourceFieldRow(label: "") {
                    VStack(alignment: .leading, spacing: 24) {
                        if model.isSubmitting {
                            LoadProgressView(
                                progress: model.checkProgress
                                    ?? .connecting(model.draft.kind, startedAt: model.submitStart),
                                previousCount: model.previousChannelCount)
                        } else if let problem = model.problem {
                            Text(problem.message)
                                .foregroundStyle(.red)
                        }
                        HStack(spacing: 30) {
                            Button {
                                model.startSubmit { _ in dismiss() }
                            } label: {
                                Text(model.isEditing ? "Save" : "Add").frame(minWidth: 180)
                            }
                            .disabled(!model.canSubmit || model.isSubmitting)
                            .accessibilityIdentifier("source-editor-add")
                            Button {
                                model.cancel()
                                dismiss()
                            } label: {
                                Text("Cancel").frame(minWidth: 180)
                            }
                            .accessibilityIdentifier("source-editor-cancel")
                        }
                        Text("Your login is stored in this device's Keychain.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 20)
            }
            .frame(maxWidth: 1300)
            // Room for the focused control's lift inside the scroll view's clip.
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        // The backdrop of the other tabs; the cover's own is pure black.
        .presentationBackground(colorScheme == .dark ? Color(white: 0.11) : Color(white: 0.93))
        // Editing starts on the first field, adding on the type buttons. `TVSourcesView` guards Back until focus lands.
        .onAppear { if model.isEditing { firstFieldFocused = true } }
        .interactiveDismissDisabled(model.isSubmitting)
        .task { await model.load() }
        .onDisappear { model.cancel() }
    }
}
