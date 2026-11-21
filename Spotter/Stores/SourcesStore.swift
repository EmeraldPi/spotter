import Foundation
import IPTVKit
import Matching
import Observation
import SpotterModels
import Storage
import SwiftUI

@MainActor @Observable
final class SourcesStore {
    private(set) var sources: [Source] = []
    private(set) var statuses: [SourceID: SourceStatus] = [:]
    private(set) var refreshing: Set<SourceID> = []
    /// The add/edit validation in flight (one sheet at a time); nil until its first update arrives.
    private(set) var checkProgress: LoadProgress?
    /// Channel-list loads in flight, per source. Guide-only refreshes never appear here.
    private(set) var refreshProgress: [SourceID: LoadProgress] = [:]
    /// +1 whenever an enabled source's channels/guide change, or a source is enabled, disabled, deleted or reordered.
    private(set) var contentRevision = 0
    /// Set when the saved sources list couldn't be read.
    private(set) var libraryProblem: SourceProblem?

    /// True once `start()` has read sources.json (success or failure).
    private(set) var hasLoaded = false

    var hasSources: Bool { !sources.isEmpty }
    var hasEnabledSources: Bool { sources.contains(where: \.isEnabled) }

    /// Set until next launch when an unreadable sources file couldn't be moved aside: nothing may be written.
    @ObservationIgnored private var isReadOnly = false
    /// Deleted sources whose secrets/cache cleanup hasn't been confirmed; persisted and retried at launch.
    @ObservationIgnored private var pendingDeletions: [SourceID] = []
    @ObservationIgnored private let library: SourceLibrary
    @ObservationIgnored private let loading: any SourceLoading
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    /// Read at every non-forced admission and every channel/guide execution decision, never cached.
    @ObservationIgnored private let refreshIntervals: @MainActor () -> SourceRefreshIntervals
    /// True while an edit reevaluation loop is draining; further edits only set `reevaluationPending`.
    @ObservationIgnored private var isReevaluating = false
    @ObservationIgnored private var reevaluationPending = false
    @ObservationIgnored private var refreshTasks: [SourceID: (token: UUID, task: Task<Void, Never>)] = [:]
    /// Cancelled (disabled/deleted) tasks that haven't finished unwinding; only used to await them.
    @ObservationIgnored private var detachedTasks: [UUID: (id: SourceID, task: Task<Void, Never>)] = [:]
    /// Identifies the current add/edit check; callbacks from a replaced or cancelled check are dropped.
    @ObservationIgnored private var checkToken = UUID()
    /// One per check validation / channels load; progress is accepted only while its load is running, so a
    /// callback queued behind the load's end can't resurrect cleared progress.
    @ObservationIgnored private var checkLoadToken: UUID?
    @ObservationIgnored private var refreshLoadTokens: [SourceID: UUID] = [:]
    @ObservationIgnored private var persistTask: Task<Bool, Never>?
    /// The one in-memory copy of enabled sources' channels and guide data, valid for `contentCacheRevision`.
    @ObservationIgnored private var contentCache: [SourceContent] = []
    @ObservationIgnored private var contentCacheRevision = -1

    init(
        library: SourceLibrary,
        loading: any SourceLoading,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        refreshIntervals: @escaping @MainActor () -> SourceRefreshIntervals = { SourceRefreshIntervals() }
    ) {
        self.library = library
        self.loading = loading
        self.now = now
        self.calendar = calendar
        self.refreshIntervals = refreshIntervals
    }

    // MARK: Lifecycle

    func start() async {
        do {
            let loaded = try await library.load()
            sources = loaded.sources
            statuses = loaded.statuses
            pendingDeletions = loaded.pendingDeletions
            for source in sources where statuses[source.id] == nil { statuses[source.id] = .empty }
            libraryProblem = nil
            contentRevision += 1
        } catch {
            // Keep the unreadable file: a later save must not overwrite it.
            do {
                try await library.quarantineSourcesFile()
            } catch {
                isReadOnly = true
            }
            sources = []
            statuses = [:]
            pendingDeletions = []
            libraryProblem = .storage
        }
        hasLoaded = true
        await retryPendingDeletions()
        await refreshIfNeeded()
    }

    func handleScenePhase(_ phase: ScenePhase) async {
        guard phase == .active else { return }
        await refreshIfNeeded()
    }

    /// The user edited the refresh ages. Only a foreground, started store reevaluates; otherwise the next
    /// launch/foreground trigger reads the edited value. Non-forced and latest-value coalesced: edits that
    /// arrive while a pass runs fold into one more pass, and in-flight loads are never cancelled or restarted.
    func refreshIntervalsDidChange(in phase: ScenePhase) async {
        guard phase == .active, hasLoaded else { return }
        reevaluationPending = true
        guard !isReevaluating else { return }
        isReevaluating = true
        defer { isReevaluating = false }
        while reevaluationPending {
            reevaluationPending = false
            await refreshIfNeeded()
        }
    }

    // MARK: Editing

    func add(_ draft: SourceDraft) async throws -> SourceID {
        guard !isReadOnly else { throw SourceProblem.storage }
        let parsed = try Self.parse(draft, existing: nil)
        let id = SourceID.new()
        let checkToken = beginCheck()
        defer { endCheck(checkToken) }
        let load = try await validate(parsed, sourceID: id, token: checkToken)
        try Task.checkCancellation()

        let source = Source(
            id: id, name: parsed.name, kind: parsed.kind, xtreamServer: parsed.server,
            xtreamUsername: parsed.username, hasGuideOverride: parsed.secrets.guideOverrideURL != nil,
            addedAt: now())
        // Past this point cancellation no longer applies: the commit is a separate task that always finishes.
        let secrets = parsed.secrets
        try await Task { try await self.commitNew(source, secrets: secrets, load: load) }.value
        _ = startRefresh(id, forceChannels: false, forceGuide: true)
        return id
    }

    func update(_ id: SourceID, with draft: SourceDraft) async throws {
        guard !isReadOnly else { throw SourceProblem.storage }
        guard let old = sources.first(where: { $0.id == id }) else { return }
        // Taken before the first await, so `cancelCheck()` invalidates this update from the start.
        let checkToken = beginCheck()
        defer { endCheck(checkToken) }
        let oldSecrets: SourceSecrets?
        do {
            oldSecrets = try await library.secrets(for: id)
        } catch {
            throw SourceProblem.storage
        }
        try Task.checkCancellation()
        guard self.checkToken == checkToken else { throw CancellationError() }
        let parsed = try Self.parse(draft, existing: oldSecrets)

        let connectionChanged = old.kind != parsed.kind
            || old.xtreamServer != parsed.server
            || old.xtreamUsername != parsed.username
            || oldSecrets?.m3uURL != parsed.secrets.m3uURL
            || oldSecrets?.xtreamPassword != parsed.secrets.xtreamPassword
        let overrideChanged = oldSecrets?.guideOverrideURL != parsed.secrets.guideOverrideURL

        let load: ChannelLoad?
        if connectionChanged {
            load = try await validate(parsed, sourceID: id, token: checkToken)
        } else {
            load = nil
        }
        try Task.checkCancellation()
        guard sources.contains(where: { $0.id == id }) else { return }
        cancelRefresh(id)

        // Same as `add`: the commit runs to completion and rolls back as a whole.
        let secrets = parsed.secrets
        let committed = try await Task {
            try await self.commitUpdate(
                id, old: old, oldSecrets: oldSecrets, parsed: parsed, secrets: secrets, load: load)
        }.value
        if committed, connectionChanged || overrideChanged {
            _ = startRefresh(id, forceChannels: false, forceGuide: true)
        }
    }

    /// Writes secrets, channel cache and `sources.json` for a new source; undoes all of it on failure.
    private func commitNew(_ source: Source, secrets: SourceSecrets, load: ChannelLoad) async throws {
        let id = source.id
        do {
            try await library.setSecrets(secrets, for: id)
            sources.append(source)
            statuses[id] = .empty
            try await commitChannels(id: id, load: load, token: nil)
            guard await persist() else { throw SourceProblem.storage }
        } catch {
            sources.removeAll { $0.id == id }
            statuses[id] = nil
            var rollbackFailed = false
            do { try await library.delete(id) } catch { rollbackFailed = true }
            if !(await persist()) { rollbackFailed = true }
            if rollbackFailed { libraryProblem = .storage }
            throw (error as? SourceProblem) ?? SourceProblem.storage
        }
    }

    /// `false` when the source disappeared meanwhile (nothing to refresh).
    private func commitUpdate(
        _ id: SourceID, old: Source, oldSecrets: SourceSecrets?, parsed: Parsed, secrets: SourceSecrets,
        load: ChannelLoad?
    ) async throws -> Bool {
        guard sources.contains(where: { $0.id == id }) else { return false }
        let oldStatus = statuses[id]
        // The old state must be readable before anything is written, or the update can't be undone.
        let oldCache: SourceCache?
        do {
            oldCache = load == nil ? nil : try await library.cache(for: id)
        } catch {
            throw SourceProblem.storage
        }
        do {
            try await library.setSecrets(secrets, for: id)
            guard let index = sources.firstIndex(where: { $0.id == id }) else { return false }
            if sources[index].name != parsed.name { bumpIfEnabled(id) }
            sources[index].name = parsed.name
            sources[index].kind = parsed.kind
            sources[index].xtreamServer = parsed.server
            sources[index].xtreamUsername = parsed.username
            sources[index].hasGuideOverride = secrets.guideOverrideURL != nil
            if let load { try await commitChannels(id: id, load: load, token: nil) }
            guard sources.contains(where: { $0.id == id }) else { return false }
            guard await persist() else { throw SourceProblem.storage }
            return true
        } catch {
            // Every step is attempted; any failure is surfaced, the original error is rethrown.
            var rollbackFailed = false
            do { try await library.setSecrets(oldSecrets, for: id) } catch { rollbackFailed = true }
            if load != nil {
                do {
                    if let cache = oldCache {
                        try await library.saveChannels(
                            cache.channels, discoveredGuideURLs: cache.discoveredGuideURLs, for: id)
                    } else {
                        try await library.deleteChannels(for: id)
                    }
                } catch { rollbackFailed = true }
            }
            if let current = sources.firstIndex(where: { $0.id == id }) {
                sources[current] = old
                statuses[id] = oldStatus
                bumpIfEnabled(id)
            }
            if !(await persist()) { rollbackFailed = true }
            if rollbackFailed { libraryProblem = .storage }
            throw (error as? SourceProblem) ?? SourceProblem.storage
        }
    }

    /// The source as editable fields. The password is never returned.
    func draft(for id: SourceID) async -> SourceDraft? {
        guard let source = sources.first(where: { $0.id == id }) else { return nil }
        let secrets = try? await library.secrets(for: id)
        return SourceDraft(
            name: source.name,
            kind: source.kind,
            m3uURL: secrets?.m3uURL?.absoluteString ?? "",
            xtreamServer: source.xtreamServer?.absoluteString ?? "",
            xtreamUsername: source.xtreamUsername ?? "",
            xtreamPassword: "",
            guideOverride: secrets?.guideOverrideURL?.absoluteString ?? "")
    }

    /// Drops the check in progress: later callbacks from it are ignored and its progress disappears at once.
    func cancelCheck() {
        checkToken = UUID()
        checkLoadToken = nil
        setCheckProgress(nil)
    }

    func previousChannelCount(for id: SourceID) -> Int? {
        guard let count = statuses[id]?.channelCount, count > 0 else { return nil }
        return count
    }

    func setEnabled(_ enabled: Bool, id: SourceID) async {
        guard !isReadOnly else { return }
        guard let index = sources.firstIndex(where: { $0.id == id }), sources[index].isEnabled != enabled else { return }
        sources[index].isEnabled = enabled
        // Stop the refresh and its progress now: nothing may land while the save is in flight.
        let wasRefreshing = !enabled && refreshTasks[id] != nil
        if !enabled { cancelRefresh(id) }
        guard await persist() else {
            if let current = sources.firstIndex(where: { $0.id == id }) { sources[current].isEnabled = !enabled }
            // A reader during the save may have cached the tentative state.
            contentRevision += 1
            if wasRefreshing { _ = startRefresh(id, forceChannels: true, forceGuide: true) }
            return
        }
        contentRevision += 1
        if enabled { _ = startRefresh(id, forceChannels: false, forceGuide: false) }
    }

    /// Persists the shorter list (with the id marked pending) first; if that fails nothing is touched.
    /// Cleanup then runs; if it fails the id stays pending and is retried at the next launch.
    func delete(_ id: SourceID) async {
        guard !isReadOnly else { return }
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        let removed = sources[index]
        let removedStatus = statuses[id]
        sources.remove(at: index)
        statuses[id] = nil
        pendingDeletions.append(id)
        // Stop the refresh and its progress now: nothing may land while the save is in flight.
        let wasRefreshing = refreshTasks[id] != nil
        cancelRefresh(id)
        guard await persist() else {
            pendingDeletions.removeAll { $0 == id }
            sources.insert(removed, at: min(index, sources.count))
            statuses[id] = removedStatus
            if wasRefreshing { _ = startRefresh(id, forceChannels: true, forceGuide: true) }
            return
        }
        contentRevision += 1
        if !(await finishDeletion(id)) { libraryProblem = .storage }
    }

    /// Removes secrets and cache; on success drops the id from the pending list. `false` when it stays pending.
    private func finishDeletion(_ id: SourceID) async -> Bool {
        do {
            try await library.delete(id)
        } catch {
            return false
        }
        pendingDeletions.removeAll { $0 == id }
        _ = await persist()
        return true
    }

    private func retryPendingDeletions() async {
        guard !isReadOnly, !pendingDeletions.isEmpty else { return }
        var allDone = true
        for id in pendingDeletions where !(await finishDeletion(id)) { allDone = false }
        if !allDone { libraryProblem = .storage }
    }

    func move(fromOffsets: IndexSet, toOffset: Int) async {
        guard !isReadOnly else { return }
        let previousOrder = sources.map(\.id)
        sources.move(fromOffsets: fromOffsets, toOffset: toOffset)
        let producedOrder = sources.map(\.id)
        guard await persist() else {
            // A reader during the save may have cached the tentative order.
            contentRevision += 1
            // A newer move may have reordered the list while this save was in flight: leave that alone.
            guard sources.map(\.id) == producedOrder else { return }
            let position = Dictionary(uniqueKeysWithValues: previousOrder.enumerated().map { ($1, $0) })
            sources.sort { (position[$0.id] ?? .max) < (position[$1.id] ?? .max) }
            return
        }
        contentRevision += 1
    }

    // MARK: Refreshing

    func refresh(_ id: SourceID, force: Bool) async {
        await startRefresh(id, forceChannels: force, forceGuide: force)?.value
    }

    func refreshIfNeeded() async {
        for source in sources where source.isEnabled {
            await refresh(source.id, force: false)
        }
    }

    /// Resolves when the source's in-flight refresh (if any) has finished.
    func waitForRefresh(_ id: SourceID) async {
        await refreshTasks[id]?.task.value
        for entry in detachedTasks.values where entry.id == id { await entry.task.value }
    }

    // MARK: Content

    /// Enabled sources in priority order (`order` 0…), cached per `contentRevision`.
    func matchContent() async -> [SourceContent] {
        let revision = contentRevision
        if contentCacheRevision == revision { return contentCache }
        var result: [SourceContent] = []
        for (order, source) in sources.filter(\.isEnabled).enumerated() {
            guard let cache = try? await library.cache(for: source.id) else { continue }
            result.append(SourceContent(
                sourceID: source.id, sourceName: source.name, order: order, channels: cache.channels,
                guideChannelIDs: Set(cache.guideChannels.map(\.id)), programmes: cache.programmes))
        }
        contentCache = result
        contentCacheRevision = revision
        return result
    }

    func channels() async -> [Channel] {
        await matchContent().flatMap(\.channels)
    }

    func programmes() async -> [Programme] {
        await matchContent().flatMap(\.programmes)
    }

    // MARK: Refresh workflow

    private func startRefresh(_ id: SourceID, forceChannels: Bool, forceGuide: Bool) -> Task<Void, Never>? {
        if let existing = refreshTasks[id] { return existing.task }
        guard sources.first(where: { $0.id == id })?.isEnabled == true else { return nil }
        let status = statuses[id] ?? .empty
        let intervals = refreshIntervals()
        guard forceChannels || forceGuide
            || SourceRefreshPolicy.needsChannels(status, now: now(), intervals: intervals)
            || SourceRefreshPolicy.needsGuide(status, now: now(), intervals: intervals)
        else { return nil }

        let token = UUID()
        refreshing.insert(id)
        let task = Task { await self.runRefresh(id, token: token, forceChannels: forceChannels, forceGuide: forceGuide) }
        refreshTasks[id] = (token, task)
        return task
    }

    private func cancelRefresh(_ id: SourceID) {
        if let entry = refreshTasks[id] {
            entry.task.cancel()
            detachedTasks[entry.token] = (id, entry.task)
        }
        refreshTasks[id] = nil
        refreshing.remove(id)
        refreshLoadTokens[id] = nil
        setRefreshProgress(id, nil)
    }

    private func isLive(_ id: SourceID, _ token: UUID?) -> Bool {
        guard let token else { return true }
        return !Task.isCancelled && refreshTasks[id]?.token == token
            && sources.first(where: { $0.id == id })?.isEnabled == true
    }

    private func runRefresh(_ id: SourceID, token: UUID, forceChannels: Bool, forceGuide: Bool) async {
        defer {
            detachedTasks[token] = nil
            if refreshTasks[id]?.token == token {
                refreshTasks[id] = nil
                refreshing.remove(id)
            }
        }
        guard let status = statuses[id] else { return }
        if forceChannels || SourceRefreshPolicy.needsChannels(status, now: now(), intervals: refreshIntervals()) {
            await refreshChannels(id, token: token)
        }
        guard isLive(id, token), let updated = statuses[id] else { return }
        if updated.channelsProblem == .credentialsMissing { return }
        if forceGuide || SourceRefreshPolicy.needsGuide(updated, now: now(), intervals: refreshIntervals()) {
            await refreshGuide(id, token: token)
        }
    }

    private func refreshChannels(_ id: SourceID, token: UUID) async {
        let secrets: SourceSecrets?
        do {
            secrets = try await library.secrets(for: id)
        } catch {
            // The secret store couldn't be read: that's a storage problem, not missing credentials.
            guard isLive(id, token) else { return }
            setProblem(id) { $0.channelsProblem = .storage }
            await persistIfLive(id, token)
            return
        }
        guard isLive(id, token),
              let source = sources.first(where: { $0.id == id }),
              let configuration = Self.configuration(for: source, secrets: secrets)
        else {
            if isLive(id, token) { setProblem(id) { $0.channelsProblem = .credentialsMissing } }
            await persistIfLive(id, token)
            return
        }
        let load: ChannelLoad
        let loadToken = UUID()
        refreshLoadTokens[id] = loadToken
        setRefreshProgress(id, .connecting(source.kind, startedAt: .now))
        defer {
            if refreshTasks[id]?.token == token {
                refreshLoadTokens[id] = nil
                setRefreshProgress(id, nil)
            }
        }
        do {
            load = try await loading.loadChannels(configuration, sourceID: id) { update in
                Task { @MainActor in self.applyRefreshProgress(update, id: id, token: token, loadToken: loadToken) }
            }
            if refreshLoadTokens[id] == loadToken { refreshLoadTokens[id] = nil }
        } catch {
            if refreshLoadTokens[id] == loadToken { refreshLoadTokens[id] = nil }
            guard isLive(id, token) else { return }
            if let problem = Self.problem(from: error, fallback: .unreachable) {
                setProblem(id) { $0.channelsProblem = problem }
            }
            await persistIfLive(id, token)
            return
        }
        guard isLive(id, token) else { return }
        setRefreshProgress(id, Self.saving(load.channels.count, after: refreshProgress[id], kind: source.kind))
        do {
            try await commitChannels(id: id, load: load, token: token)
        } catch {
            guard isLive(id, token) else { return }
            setProblem(id) { $0.channelsProblem = .storage }
        }
        await persistIfLive(id, token)
    }

    private func refreshGuide(_ id: SourceID, token: UUID) async {
        let secrets: SourceSecrets?
        let cache: SourceCache?
        do {
            secrets = try await library.secrets(for: id)
            cache = try await library.cache(for: id)
        } catch {
            // Reading the secret store or the cache failed: a storage problem, not a guide problem.
            guard isLive(id, token) else { return }
            setProblem(id) { $0.guideProblem = .storage }
            await persistIfLive(id, token)
            return
        }
        guard let secrets else {
            guard isLive(id, token) else { return }
            setProblem(id) { $0.guideProblem = .credentialsMissing }
            await persistIfLive(id, token)
            return
        }
        do {
            let discovered = cache?.discoveredGuideURLs ?? []
            let urls = GuideURLs.candidates(override: secrets.guideOverrideURL, discovered: discovered)
            guard isLive(id, token) else { return }

            guard !urls.isEmpty else {
                // Nothing to download (an M3U without a guide address): not an error.
                setProblem(id) {
                    $0.guideProblem = nil
                    $0.guideRefreshedAt = self.now()
                }
                await persistIfLive(id, token)
                return
            }

            let load = try await loading.loadGuide(urls: urls, window: GuideWindow.around(now: now(), calendar: calendar))
            guard isLive(id, token) else { return }
            let relinked = GuideLinker.link(cache?.channels ?? [], to: load.guide.channels)
            let programmeCount = load.guide.programmes.count
            let date = now()

            // Guide first: if the guide write fails nothing changed; if only the channel write fails the guide
            // is new and the stored links are stale (consumers treat unknown guide ids as unlinked).
            do {
                try await library.saveGuide(channels: load.guide.channels, programmes: load.guide.programmes, for: id)
            } catch {
                guard isLive(id, token) else { return }
                setProblem(id) { $0.guideProblem = .storage }
                await persistIfLive(id, token)
                return
            }
            guard isLive(id, token) else { return }
            var channelsSaved = true
            if let cache, !cache.channels.isEmpty {
                do {
                    try await library.saveChannels(relinked, discoveredGuideURLs: discovered, for: id)
                } catch {
                    channelsSaved = false
                }
                guard isLive(id, token) else { return }
            }
            let linked = relinked.count { $0.guideChannelID != nil }
            setProblem(id) {
                $0.programmeCount = programmeCount
                $0.guideRefreshedAt = date
                if channelsSaved {
                    $0.linkedChannelCount = linked
                    $0.guideProblem = nil
                } else {
                    $0.guideProblem = .storage
                }
            }
            bumpIfEnabled(id)
        } catch {
            guard isLive(id, token) else { return }
            if let problem = Self.problem(from: error, fallback: .guideUnavailable) {
                setProblem(id) { $0.guideProblem = problem }
            }
        }
        await persistIfLive(id, token)
    }

    /// Links `load` against the cached guide channels, saves it, and updates the status. Throws on storage failure.
    private func commitChannels(id: SourceID, load: ChannelLoad, token: UUID?) async throws {
        let cache = try await library.cache(for: id)
        let guideChannels = cache?.guideChannels ?? []
        let linked = guideChannels.isEmpty ? load.channels : GuideLinker.link(load.channels, to: guideChannels)
        guard isLive(id, token) else { return }
        try await library.saveChannels(linked, discoveredGuideURLs: load.guideURLs, for: id)
        guard isLive(id, token) else { return }
        let count = linked.count
        let linkedCount = linked.count { $0.guideChannelID != nil }
        let date = now()
        setProblem(id) {
            $0.channelCount = count
            $0.linkedChannelCount = linkedCount
            $0.channelsRefreshedAt = date
            $0.accountExpiresAt = load.account?.expiresAt
            $0.maxConnections = load.account?.maxConnections
            $0.channelsProblem = nil
        }
        bumpIfEnabled(id)
    }

    private func setProblem(_ id: SourceID, _ change: (inout SourceStatus) -> Void) {
        guard sources.contains(where: { $0.id == id }) else { return }
        var status = statuses[id] ?? .empty
        change(&status)
        statuses[id] = status
    }

    private func bumpIfEnabled(_ id: SourceID) {
        if sources.first(where: { $0.id == id })?.isEnabled == true { contentRevision += 1 }
    }

    private func validate(_ parsed: Parsed, sourceID: SourceID, token: UUID) async throws -> ChannelLoad {
        let load: ChannelLoad
        let loadToken = UUID()
        if checkToken == token { checkLoadToken = loadToken }
        do {
            load = try await loading.loadChannels(parsed.configuration, sourceID: sourceID) { update in
                Task { @MainActor in self.applyCheckProgress(update, token: token, loadToken: loadToken) }
            }
            if checkLoadToken == loadToken { checkLoadToken = nil }
        } catch {
            if checkLoadToken == loadToken { checkLoadToken = nil }
            throw Self.problem(from: error, fallback: .unreachable) ?? CancellationError()
        }
        if checkToken == token {
            setCheckProgress(Self.saving(load.channels.count, after: checkProgress, kind: parsed.kind))
        }
        return load
    }

    // MARK: Progress

    private func beginCheck() -> UUID {
        let token = UUID()
        checkToken = token
        checkLoadToken = nil
        setCheckProgress(nil)
        return token
    }

    private func endCheck(_ token: UUID) {
        if checkToken == token { setCheckProgress(nil) }
    }

    private func applyCheckProgress(_ update: LoadProgress, token: UUID, loadToken: UUID) {
        guard checkToken == token, checkLoadToken == loadToken, checkProgress?.phase != .saving else { return }
        setCheckProgress(update)
    }

    private func applyRefreshProgress(_ update: LoadProgress, id: SourceID, token: UUID, loadToken: UUID) {
        guard refreshTasks[id]?.token == token, refreshLoadTokens[id] == loadToken, refreshProgress[id]?.phase != .saving else { return }
        setRefreshProgress(id, update)
    }

    private func setCheckProgress(_ value: LoadProgress?) {
        if checkProgress != value { checkProgress = value }
    }

    private func setRefreshProgress(_ id: SourceID, _ value: LoadProgress?) {
        if refreshProgress[id] != value { refreshProgress[id] = value }
    }

    private static func saving(_ count: Int, after previous: LoadProgress?, kind: SourceKind) -> LoadProgress {
        LoadProgress(
            phase: .saving, kind: kind, channels: count, bytesReceived: previous?.bytesReceived ?? 0,
            bytesExpected: nil, startedAt: previous?.startedAt ?? .now)
    }

    // MARK: Persistence

    /// Serialized: each write waits for the previous one and saves the latest state.
    private func persist() async -> Bool {
        guard !isReadOnly else { return false }
        let previous = persistTask
        let task = Task { () -> Bool in
            _ = await previous?.value
            let saved = await self.writeLibrary()
            self.libraryProblem = saved ? nil : .storage
            return saved
        }
        persistTask = task
        return await task.value
    }

    private func persistIfLive(_ id: SourceID, _ token: UUID) async {
        guard isLive(id, token) else { return }
        _ = await persist()
    }

    private func writeLibrary() async -> Bool {
        do {
            try await library.save(sources: sources, statuses: statuses, pendingDeletions: pendingDeletions)
            return true
        } catch {
            return false
        }
    }

    // MARK: Parsing

    private struct Parsed {
        var name: String
        var kind: SourceKind
        var server: URL?
        var username: String?
        var secrets: SourceSecrets

        var configuration: SourceConfiguration {
            let override = secrets.guideOverrideURL
            switch kind {
            case .m3u:
                // `parse` guarantees these.
                return .m3u(url: secrets.m3uURL ?? URL(fileURLWithPath: "/"), guideOverride: override)
            case .xtream:
                return .xtream(
                    XtreamCredentials(
                        server: server ?? URL(fileURLWithPath: "/"), username: username ?? "",
                        password: secrets.xtreamPassword ?? ""),
                    guideOverride: override)
            }
        }
    }

    private static func parse(_ draft: SourceDraft, existing: SourceSecrets?) throws -> Parsed {
        var override: URL?
        if !draft.guideOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let url = httpURL(draft.guideOverride) else { throw SourceProblem.invalidAddress }
            override = url
        }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        switch draft.kind {
        case .m3u:
            guard let url = httpURL(draft.m3uURL) else { throw SourceProblem.invalidAddress }
            return Parsed(
                name: name.isEmpty ? (url.host() ?? "Playlist") : name, kind: .m3u, server: nil, username: nil,
                secrets: SourceSecrets(m3uURL: url, guideOverrideURL: override))
        case .xtream:
            let server = try XtreamServer.normalize(draft.xtreamServer)
            let username = draft.xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines)
            let password = draft.xtreamPassword.isEmpty ? existing?.xtreamPassword : draft.xtreamPassword
            guard !username.isEmpty, let password, !password.isEmpty else { throw SourceProblem.credentialsMissing }
            return Parsed(
                name: name.isEmpty ? (server.host() ?? "Xtream") : name, kind: .xtream, server: server,
                username: username, secrets: SourceSecrets(xtreamPassword: password, guideOverrideURL: override))
        }
    }

    private static func httpURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty
        else { return nil }
        return url
    }

    private static func configuration(for source: Source, secrets: SourceSecrets?) -> SourceConfiguration? {
        guard let secrets else { return nil }
        switch source.kind {
        case .m3u:
            guard let url = secrets.m3uURL else { return nil }
            return .m3u(url: url, guideOverride: secrets.guideOverrideURL)
        case .xtream:
            guard let server = source.xtreamServer, let username = source.xtreamUsername,
                  let password = secrets.xtreamPassword
            else { return nil }
            return .xtream(
                XtreamCredentials(server: server, username: username, password: password),
                guideOverride: secrets.guideOverrideURL)
        }
    }

    /// `nil` means cancellation: stop silently.
    private static func problem(from error: any Error, fallback: SourceProblem) -> SourceProblem? {
        if error is CancellationError { return nil }
        return (error as? SourceProblem) ?? fallback
    }
}

#if DEBUG
extension SourcesStore {
    /// Previews only: shows state without touching disk or network.
    func seedForPreview(sources: [Source], statuses: [SourceID: SourceStatus], refreshing: Set<SourceID>) {
        self.sources = sources
        self.statuses = statuses
        self.refreshing = refreshing
    }
}
#endif
