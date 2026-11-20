import Foundation
import IPTVKit
import SpotterModels
import Storage
@testable import Spotter

/// Suspends callers until `open()`; lets a test hold a load mid-flight.
actor Gate {
    private var isOpen = false
    private(set) var entered = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func pass() async {
        entered += 1
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

actor StubSourceLoading: SourceLoading {
    typealias ChannelsHandler = @Sendable (SourceConfiguration, SourceID) async throws -> ChannelLoad
    typealias GuideHandler = @Sendable ([URL], GuideWindow) async throws -> GuideLoad

    /// Like `ChannelsHandler`, but receives the progress callback the store passed in.
    typealias ProgressHandler = @Sendable (SourceConfiguration, SourceID, (@Sendable (LoadProgress) -> Void)?) async throws -> ChannelLoad

    private var channelsHandler: ChannelsHandler
    private var progressHandler: ProgressHandler?
    private var guideHandler: GuideHandler
    private(set) var channelCalls = 0
    private(set) var channelSourceIDs: [SourceID] = []
    private(set) var guideCalls = 0
    private(set) var guideURLsHistory: [[URL]] = []
    private(set) var configurations: [SourceConfiguration] = []

    init(
        channels: @escaping ChannelsHandler = { _, id in StubSourceLoading.channelLoad(id) },
        guide: @escaping GuideHandler = { _, _ in StubSourceLoading.guideLoad() },
        channelsWithProgress: ProgressHandler? = nil
    ) {
        channelsHandler = channels
        progressHandler = channelsWithProgress
        guideHandler = guide
    }

    func setChannels(_ handler: @escaping ChannelsHandler) { channelsHandler = handler }
    func setChannelsWithProgress(_ handler: ProgressHandler?) { progressHandler = handler }
    func setGuide(_ handler: @escaping GuideHandler) { guideHandler = handler }

    func loadChannels(
        _ configuration: SourceConfiguration, sourceID: SourceID, progress: (@Sendable (LoadProgress) -> Void)?
    ) async throws -> ChannelLoad {
        channelCalls += 1
        channelSourceIDs.append(sourceID)
        configurations.append(configuration)
        if let progressHandler { return try await progressHandler(configuration, sourceID, progress) }
        let handler = channelsHandler
        return try await handler(configuration, sourceID)
    }

    func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad {
        guideCalls += 1
        guideURLsHistory.append(urls)
        let handler = guideHandler
        return try await handler(urls, window)
    }

    // MARK: Fixtures

    static let guideURL = URL(string: "http://guide.example.com/epg.xml")!

    static func channelLoad(_ id: SourceID, guideURLs: [URL] = [guideURL]) -> ChannelLoad {
        ChannelLoad(
            channels: [
                Channel(
                    id: ChannelID(sourceID: id, key: "1"), sourceID: id, name: "ESPN HD", normalizedName: "espn",
                    tvgID: "espn.us", streamURL: URL(string: "http://stream.example.com/1.ts")!),
                Channel(
                    id: ChannelID(sourceID: id, key: "2"), sourceID: id, name: "Mystery", normalizedName: "mystery",
                    streamURL: URL(string: "http://stream.example.com/2.ts")!),
            ],
            guideURLs: guideURLs, account: nil)
    }

    static func guideLoad() -> GuideLoad {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return GuideLoad(guide: XMLTVGuide(
            channels: [GuideChannel(id: "espn.us", displayNames: ["ESPN"])],
            programmes: [
                Programme(guideChannelID: "espn.us", start: now, stop: now.addingTimeInterval(3600), title: "Game"),
                Programme(guideChannelID: "espn.us", start: now.addingTimeInterval(3600), stop: now.addingTimeInterval(7200), title: "Post"),
            ]))
    }
}

/// Wraps a secret store; while armed, writes to per-source secrets suspend until the gate opens.
/// Used to park an operation on a `SourceLibrary` per-source chain so later writes queue behind it.
actor GatedSecretStore: SecretStore {
    private let base = InMemorySecretStore()
    private var gate: Gate?
    private var readGate: Gate?

    func arm(_ gate: Gate) { self.gate = gate }
    /// While armed, reads of per-source secrets suspend until the gate opens.
    func armReads(_ gate: Gate) { readGate = gate }

    func data(for account: String) async throws -> Data? {
        if account.hasPrefix("source."), let readGate { await readGate.pass() }
        return try await base.data(for: account)
    }

    func setData(_ data: Data?, for account: String) async throws {
        if account.hasPrefix("source."), let gate { await gate.pass() }
        try await base.setData(data, for: account)
    }

    func storeIfAbsent(_ data: Data, for account: String) async throws -> Data {
        try await base.storeIfAbsent(data, for: account)
    }
}

/// Counts writes to per-source secrets; can be told to fail deletions.
actor SpyingSecretStore: SecretStore {
    private let base = InMemorySecretStore()
    private(set) var sourceWrites = 0
    private var failsDeletes = false
    private var failsReads = false

    func failDeletes() { failsDeletes = true }
    func allowDeletes() { failsDeletes = false }
    func failReads() { failsReads = true }

    func data(for account: String) async throws -> Data? {
        if failsReads, account.hasPrefix("source.") { throw CocoaError(.fileReadUnknown) }
        return try await base.data(for: account)
    }

    func setData(_ data: Data?, for account: String) async throws {
        if account.hasPrefix("source.") {
            sourceWrites += 1
            if data == nil, failsDeletes { throw CocoaError(.fileWriteUnknown) }
        }
        try await base.setData(data, for: account)
    }

    func storeIfAbsent(_ data: Data, for account: String) async throws -> Data {
        try await base.storeIfAbsent(data, for: account)
    }
}


/// Parks callers one at a time: `wait()` suspends until the test calls `release()`.
actor StepGate {
    private(set) var waiting = 0
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        waiting += 1
        await withCheckedContinuation { continuations.append($0) }
    }

    func release() {
        guard !continuations.isEmpty else { return }
        continuations.removeFirst().resume()
    }
}
