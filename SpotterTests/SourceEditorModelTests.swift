import Foundation
import IPTVKit
import SpotterModels
import Storage
import Testing
@testable import Spotter
@testable import Storage

@MainActor
struct SourceEditorModelTests {
    @MainActor struct Env {
        let store: SourcesStore
        let library: SourceLibrary
        let loading: StubSourceLoading
    }

    private func makeEnv(loading: StubSourceLoading = StubSourceLoading()) -> Env {
        let root = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let library = SourceLibrary(
            secrets: InMemorySecretStore(),
            sourcesFile: root.appending(path: "sources.json"),
            cacheRoot: { id in root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) })
        let store = SourcesStore(library: library, loading: loading, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        return Env(store: store, library: library, loading: loading)
    }

    // MARK: Required fields

    @Test func m3uRequiresURL() {
        let model = SourceEditorModel(route: .add, store: makeEnv().store)
        #expect(!model.canSubmit)
        model.draft.m3uURL = "   "
        #expect(!model.canSubmit)
        model.draft.m3uURL = "http://example.com/list.m3u"
        #expect(model.canSubmit)
    }

    @Test func xtreamRequiresServerUsernameAndPasswordWhenAdding() {
        let model = SourceEditorModel(route: .add, store: makeEnv().store)
        model.draft.kind = .xtream
        #expect(!model.canSubmit)
        model.draft.xtreamServer = "example.com:8080"
        model.draft.xtreamUsername = "user"
        #expect(!model.canSubmit)
        model.draft.xtreamPassword = "pw"
        #expect(model.canSubmit)
        model.draft.xtreamUsername = " "
        #expect(!model.canSubmit)
    }

    @Test func nameIsOptional() {
        let model = SourceEditorModel(route: .add, store: makeEnv().store)
        model.draft.m3uURL = "http://example.com/list.m3u"
        #expect(model.draft.name.isEmpty)
        #expect(model.canSubmit)
    }

    // MARK: Editing starts with the source's own fields

    /// Without this the editor opens as M3U and swaps its fields after the async load, which drops focus on tvOS.
    @Test func editingShowsTheStoredFieldsBeforeTheLoginLoads() {
        let env = makeEnv()
        let source = Source(
            id: SourceID(rawValue: UUID()), name: "Trex", kind: .xtream,
            xtreamServer: URL(string: "http://example.com:8080"), xtreamUsername: "user", addedAt: .now)
        env.store.seedForPreview(sources: [source], statuses: [:], refreshing: [])
        let model = SourceEditorModel(route: .edit(source.id), store: env.store)
        #expect(model.draft.kind == .xtream)
        #expect(model.draft.name == "Trex")
        #expect(model.draft.xtreamServer == "http://example.com:8080")
        #expect(model.draft.xtreamUsername == "user")
        #expect(model.draft.xtreamPassword.isEmpty)
    }

    // MARK: Default names

    @Test func defaultNameForM3U() {
        let model = SourceEditorModel(route: .add, store: makeEnv().store)
        #expect(model.defaultName == "M3U Playlist")
    }

    @Test func defaultNameForXtreamIsHost() {
        let model = SourceEditorModel(route: .add, store: makeEnv().store)
        model.draft.kind = .xtream
        #expect(model.defaultName == "Xtream")
        model.draft.xtreamServer = "example.com:8080"
        #expect(model.defaultName == "example.com")
        model.draft.xtreamServer = "https://tv.example.org/panel"
        #expect(model.defaultName == "tv.example.org")
    }

    @Test func blankNameGetsDefaultOnSubmit() async throws {
        let env = makeEnv()
        let model = SourceEditorModel(route: .add, store: env.store)
        model.draft.m3uURL = "http://example.com/list.m3u"
        #expect(await model.submit())
        #expect(env.store.sources.map(\.name) == ["M3U Playlist"])
    }

    @Test func typedNameIsKept() async throws {
        let env = makeEnv()
        let model = SourceEditorModel(route: .add, store: env.store)
        model.draft.name = "  Home  "
        model.draft.m3uURL = "http://example.com/list.m3u"
        #expect(await model.submit())
        #expect(env.store.sources.map(\.name) == ["Home"])
    }

    // MARK: Submit

    @Test func successfulSubmitReturnsTrueWithoutProblem() async {
        let env = makeEnv()
        let model = SourceEditorModel(route: .add, store: env.store)
        model.draft.m3uURL = "http://example.com/list.m3u"
        #expect(await model.submit())
        #expect(model.problem == nil)
        #expect(!model.isSubmitting)
        #expect(env.store.sources.count == 1)
    }

    @Test func invalidAddressIsSurfacedFromStore() async {
        let env = makeEnv()
        let model = SourceEditorModel(route: .add, store: env.store)
        model.draft.m3uURL = "not a url"
        #expect(await model.submit() == false)
        #expect(model.problem == .invalidAddress)
        #expect(!model.isSubmitting)
        #expect(env.store.sources.isEmpty)
    }

    @Test func serverRejectionIsSurfacedAndClearedOnRetry() async {
        let loading = StubSourceLoading(channels: { _, _ in throw SourceProblem.unauthorized })
        let env = makeEnv(loading: loading)
        let model = SourceEditorModel(route: .add, store: env.store)
        model.draft.kind = .xtream
        model.draft.xtreamServer = "example.com:8080"
        model.draft.xtreamUsername = "user"
        model.draft.xtreamPassword = "wrong"
        #expect(await model.submit() == false)
        #expect(model.problem == .unauthorized)
        #expect(env.store.sources.isEmpty)

        await loading.setChannels { _, id in StubSourceLoading.channelLoad(id) }
        #expect(await model.submit())
        #expect(model.problem == nil)
    }

    @Test func isSubmittingTogglesAroundSubmit() async {
        let gate = Gate()
        let loading = StubSourceLoading(channels: { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(loading: loading)
        let model = SourceEditorModel(route: .add, store: env.store)
        model.draft.m3uURL = "http://example.com/list.m3u"
        #expect(!model.isSubmitting)
        let task = Task { await model.submit() }
        while await gate.entered == 0 { await Task.yield() }
        #expect(model.isSubmitting)
        #expect(!model.canSubmit)
        await gate.open()
        #expect(await task.value)
        #expect(!model.isSubmitting)
    }

    // MARK: Edit

    @Test func editLoadsDraftWithBlankPasswordAndDoesNotRequireOne() async throws {
        let env = makeEnv()
        let id = try await env.store.add(SourceDraft(
            name: "Xt", kind: .xtream, xtreamServer: "example.com:8080", xtreamUsername: "user", xtreamPassword: "pw"))
        let model = SourceEditorModel(route: .edit(id), store: env.store)
        await model.load()
        #expect(model.isEditing)
        #expect(model.draft.name == "Xt")
        #expect(model.draft.kind == .xtream)
        #expect(model.draft.xtreamUsername == "user")
        #expect(model.draft.xtreamPassword.isEmpty)
        #expect(model.canSubmit)
    }

    @Test func editWithBlankPasswordKeepsStoredPassword() async throws {
        let env = makeEnv()
        let id = try await env.store.add(SourceDraft(
            name: "Xt", kind: .xtream, xtreamServer: "example.com:8080", xtreamUsername: "user", xtreamPassword: "pw"))
        let model = SourceEditorModel(route: .edit(id), store: env.store)
        await model.load()
        model.draft.name = "Renamed"
        #expect(await model.submit())
        #expect(env.store.sources.first?.name == "Renamed")
        #expect(try await env.library.secrets(for: id)?.xtreamPassword == "pw")
    }

    @Test func editCanReplacePassword() async throws {
        let env = makeEnv()
        let id = try await env.store.add(SourceDraft(
            name: "Xt", kind: .xtream, xtreamServer: "example.com:8080", xtreamUsername: "user", xtreamPassword: "pw"))
        let model = SourceEditorModel(route: .edit(id), store: env.store)
        await model.load()
        model.draft.xtreamPassword = "new"
        #expect(await model.submit())
        #expect(try await env.library.secrets(for: id)?.xtreamPassword == "new")
    }

    @Test func editM3URequiresURL() async throws {
        let env = makeEnv()
        let id = try await env.store.add(SourceDraft(name: "Home", kind: .m3u, m3uURL: "http://example.com/list.m3u"))
        let model = SourceEditorModel(route: .edit(id), store: env.store)
        await model.load()
        #expect(model.draft.m3uURL == "http://example.com/list.m3u")
        #expect(model.canSubmit)
        model.draft.m3uURL = ""
        #expect(!model.canSubmit)
    }

    // MARK: Cancel and stale errors

    @Test func cancelDuringSubmitLeavesNoProblemAndStopsSubmitting() async {
        let gate = Gate()
        let loading = StubSourceLoading(channels: { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(loading: loading)
        let model = SourceEditorModel(route: .add, store: env.store)
        model.draft.m3uURL = "http://example.com/list.m3u"
        model.startSubmit { _ in }
        while await gate.entered == 0 { await Task.yield() }
        #expect(model.isSubmitting)
        model.cancel()
        await gate.open()
        while model.isSubmitting { await Task.yield() }
        #expect(model.problem == nil)
        #expect(env.store.sources.isEmpty)
    }

    @Test func editingTheDraftClearsTheProblem() async {
        let env = makeEnv()
        let model = SourceEditorModel(route: .add, store: env.store)
        model.draft.m3uURL = "not a url"
        #expect(await model.submit() == false)
        #expect(model.problem == .invalidAddress)
        model.draft.m3uURL = "http://example.com/list.m3u"
        #expect(model.problem == nil)
    }

    // MARK: Xtream suggestion

    private static let exportURL = "http://h.example.com:8080/get.php?username=u&password=p&type=m3u_plus&output=ts"

    @Test func suggestsXtreamForAnExportAddress() {
        let model = SourceEditorModel(route: .add, store: makeEnv().store)
        #expect(!model.xtreamSuggestion)
        model.draft.m3uURL = "http://example.com/list.m3u"
        #expect(!model.xtreamSuggestion)
        model.draft.m3uURL = Self.exportURL
        #expect(model.xtreamSuggestion)
    }

    @Test func noSuggestionForXtreamKindOrWhenEditing() async throws {
        let env = makeEnv()
        let model = SourceEditorModel(route: .add, store: env.store)
        model.draft.m3uURL = Self.exportURL
        model.draft.kind = .xtream
        #expect(!model.xtreamSuggestion)

        let id = try await env.store.add(SourceDraft(name: "Home", kind: .m3u, m3uURL: "http://example.com/list.m3u"))
        let editing = SourceEditorModel(route: .edit(id), store: env.store)
        editing.draft.m3uURL = Self.exportURL
        #expect(!editing.xtreamSuggestion)
    }

    @Test func useXtreamInsteadFillsFieldsAndClearsTheURL() {
        let model = SourceEditorModel(route: .add, store: makeEnv().store)
        model.draft.name = "Mine"
        model.draft.guideOverride = "http://guide.example.com/x.xml"
        model.draft.m3uURL = Self.exportURL
        model.useXtreamInstead()
        #expect(model.draft.kind == .xtream)
        #expect(model.draft.xtreamServer == "http://h.example.com:8080")
        #expect(model.draft.xtreamUsername == "u")
        #expect(model.draft.xtreamPassword == "p")
        #expect(model.draft.m3uURL.isEmpty)
        #expect(model.draft.name == "Mine")
        #expect(model.draft.guideOverride == "http://guide.example.com/x.xml")
        #expect(!model.xtreamSuggestion)
        #expect(model.canSubmit)
    }

    @Test func useXtreamInsteadDoesNothingWithoutCredentials() {
        let model = SourceEditorModel(route: .add, store: makeEnv().store)
        model.draft.m3uURL = "http://example.com/list.m3u"
        model.useXtreamInstead()
        #expect(model.draft.kind == .m3u)
        #expect(model.draft.m3uURL == "http://example.com/list.m3u")
    }

    @Test func loadingTheDraftDoesNotClearAProblemSeededBeforeIt() async throws {
        let env = makeEnv()
        let id = try await env.store.add(SourceDraft(name: "Home", kind: .m3u, m3uURL: "http://example.com/list.m3u"))
        let model = SourceEditorModel(route: .edit(id), store: env.store)
        await model.load()
        #expect(model.problem == nil)
    }
}
