import Foundation
import IPTVKit
import SpotterModels
import SwiftUI
import Testing
import Storage
@testable import Spotter
@testable import Storage

@MainActor
struct SourceRefreshSettingsTests {
    @MainActor struct Env {
        let store: SourcesStore
        let library: SourceLibrary
        let loading: StubSourceLoading
        let clock: TestClock
        let intervals: Box<SourceRefreshIntervals>
    }

    private func makeEnv(
        loading: StubSourceLoading = StubSourceLoading(),
        intervals: SourceRefreshIntervals = SourceRefreshIntervals()
    ) -> Env {
        let root = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let library = SourceLibrary(
            secrets: InMemorySecretStore(), sourcesFile: root.appending(path: "sources.json"),
            cacheRoot: { id in root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) })
        let clock = TestClock()
        let box = Box(intervals)
        let store = SourcesStore(
            library: library, loading: loading, now: { clock.now }, refreshIntervals: { box.value })
        return Env(store: store, library: library, loading: loading, clock: clock, intervals: box)
    }

    private let draft = SourceDraft(name: "Home", kind: .m3u, m3uURL: "http://example.com/list.m3u?token=secret-token")

    /// A started store with one freshly added, settled source.
    private func settled(_ env: Env) async throws -> SourceID {
        await env.store.start()
        let id = try await env.store.add(draft)
        await env.store.waitForRefresh(id)
        return id
    }

    private func counts(_ env: Env) async -> (channels: Int, guide: Int) {
        (await env.loading.channelCalls, await env.loading.guideCalls)
    }

    @Test func editReevaluatesDueSourcesInSession() async throws {
        let env = makeEnv()
        let id = try await settled(env)
        let before = await counts(env)
        env.clock.advance(hours: 3)
        env.intervals.value = SourceRefreshIntervals(channelsHours: 2, guideHours: 4)
        await env.store.refreshIntervalsDidChange(in: .active)
        await env.store.waitForRefresh(id)
        let after = await counts(env)
        #expect(after.channels == before.channels + 1)
        #expect(after.guide == before.guide + 1)
        #expect(env.store.statuses[id]?.channelsRefreshedAt == env.clock.now)
    }

    @Test func guideOnlyShorteningDoesNotReloadChannels() async throws {
        let env = makeEnv()
        let id = try await settled(env)
        let before = await counts(env)
        env.clock.advance(hours: 2)
        env.intervals.value = SourceRefreshIntervals(channelsHours: 24, guideHours: 1)
        await env.store.refreshIntervalsDidChange(in: .active)
        await env.store.waitForRefresh(id)
        let after = await counts(env)
        #expect(after.channels == before.channels)
        #expect(after.guide == before.guide + 1)
    }

    @Test func lengtheningSuppressesNextAutomaticRefresh() async throws {
        let env = makeEnv(intervals: SourceRefreshIntervals(channelsHours: 2, guideHours: 1))
        let id = try await settled(env)
        let before = await counts(env)
        env.clock.advance(hours: 3)
        env.intervals.value = SourceRefreshIntervals(channelsHours: 24, guideHours: 24)
        await env.store.refreshIntervalsDidChange(in: .active)
        await env.store.handleScenePhase(.active)
        await env.store.waitForRefresh(id)
        #expect(await counts(env) == before)
    }

    @Test func manualForceStillRefreshesBoth() async throws {
        let env = makeEnv()
        let id = try await settled(env)
        let before = await counts(env)
        env.intervals.value = SourceRefreshIntervals(channelsHours: 168, guideHours: 24)
        await env.store.refresh(id, force: true)
        let after = await counts(env)
        #expect(after.channels == before.channels + 1)
        #expect(after.guide == before.guide + 1)
    }

    @Test func editBeforeStartOrInBackgroundMakesNoRequest() async throws {
        let env = makeEnv()
        // Before start: not loaded, nothing happens.
        env.intervals.value = SourceRefreshIntervals(channelsHours: 1, guideHours: 1)
        await env.store.refreshIntervalsDidChange(in: .active)
        #expect(await counts(env) == (0, 0))

        env.intervals.value = SourceRefreshIntervals()
        let id = try await settled(env)
        let before = await counts(env)
        env.clock.advance(hours: 3)
        env.intervals.value = SourceRefreshIntervals(channelsHours: 2, guideHours: 1)
        await env.store.refreshIntervalsDidChange(in: .background)
        await env.store.refreshIntervalsDidChange(in: .inactive)
        await env.store.waitForRefresh(id)
        #expect(await counts(env) == before)

        // Foreground afterwards uses the edited value.
        await env.store.handleScenePhase(.active)
        await env.store.waitForRefresh(id)
        let after = await counts(env)
        #expect(after.channels == before.channels + 1)
        #expect(after.guide == before.guide + 1)
    }

    @Test func guideDecisionRereadsChangedInterval() async throws {
        let gate = Gate()
        let env = makeEnv()
        let id = try await settled(env)
        env.clock.advance(hours: 2)
        // The channel load fails, so channels are not "newer than the guide": only the guide age decides.
        await env.loading.setChannels { _, _ in
            await gate.pass()
            throw SourceProblem.unreachable
        }
        // Admission: channels due (1 h), guide not due (24 h).
        env.intervals.value = SourceRefreshIntervals(channelsHours: 1, guideHours: 24)
        let guideBefore = await env.loading.guideCalls
        let task = Task { await env.store.refresh(id, force: false) }
        while await gate.entered == 0 { await Task.yield() }
        // Edit while channel work is gated: the guide decision must reread the interval (guide aged 2 h).
        env.intervals.value = SourceRefreshIntervals(channelsHours: 1, guideHours: 1)
        await gate.open()
        await task.value
        #expect(env.store.statuses[id]?.channelsProblem == .unreachable)
        #expect(await env.loading.guideCalls == guideBefore + 1)
    }

    @Test func guideDecisionKeepsGuideWhenIntervalLengthenedMidFlight() async throws {
        let gate = Gate()
        let env = makeEnv()
        let id = try await settled(env)
        env.clock.advance(hours: 2)
        await env.loading.setChannels { _, _ in
            await gate.pass()
            throw SourceProblem.unreachable
        }
        env.intervals.value = SourceRefreshIntervals(channelsHours: 1, guideHours: 1)
        let guideBefore = await env.loading.guideCalls
        let task = Task { await env.store.refresh(id, force: false) }
        while await gate.entered == 0 { await Task.yield() }
        env.intervals.value = SourceRefreshIntervals(channelsHours: 1, guideHours: 24)
        await gate.open()
        await task.value
        #expect(await env.loading.guideCalls == guideBefore)
    }

    @Test func guideOnlyEditStartsRefreshAfterAdmissionSuppressed() async throws {
        // Admission under 24 h finds nothing due; after the edit to 1 h the same store starts a guide refresh.
        let env = makeEnv()
        let id = try await settled(env)
        env.clock.advance(hours: 2)
        env.intervals.value = SourceRefreshIntervals(channelsHours: 24, guideHours: 24)
        await env.store.handleScenePhase(.active)
        await env.store.waitForRefresh(id)
        let idle = await counts(env)
        env.intervals.value = SourceRefreshIntervals(channelsHours: 24, guideHours: 1)
        await env.store.refreshIntervalsDidChange(in: .active)
        await env.store.waitForRefresh(id)
        let after = await counts(env)
        #expect(after.channels == idle.channels)
        #expect(after.guide == idle.guide + 1)
    }

    @Test func editDuringInFlightCoalesces() async throws {
        let gate = Gate()
        let env = makeEnv()
        let id = try await settled(env)
        let before = await counts(env)
        await env.loading.setChannels { _, sourceID in
            await gate.pass()
            return StubSourceLoading.channelLoad(sourceID)
        }
        env.clock.advance(hours: 30)
        let first = Task { await env.store.refresh(id, force: false) }
        while await gate.entered == 0 { await Task.yield() }
        env.intervals.value = SourceRefreshIntervals(channelsHours: 2, guideHours: 1)
        let edit = Task { await env.store.refreshIntervalsDidChange(in: .active) }
        env.intervals.value = SourceRefreshIntervals(channelsHours: 1, guideHours: 1)
        let edit2 = Task { await env.store.refreshIntervalsDidChange(in: .active) }
        for _ in 0..<20 { await Task.yield() }
        #expect(await gate.entered == 1)
        #expect(env.store.refreshing.contains(id))
        await gate.open()
        await first.value
        await edit.value
        await edit2.value
        let after = await counts(env)
        #expect(after.channels == before.channels + 1)
        #expect(after.guide == before.guide + 1)
        #expect(env.store.statuses[id]?.channelsProblem == nil)
    }

    @Test func disabledSourcesAreUntouched() async throws {
        let env = makeEnv()
        let id = try await settled(env)
        await env.store.setEnabled(false, id: id)
        await env.store.waitForRefresh(id)
        let before = await counts(env)
        env.clock.advance(hours: 30)
        env.intervals.value = SourceRefreshIntervals(channelsHours: 1, guideHours: 1)
        await env.store.refreshIntervalsDidChange(in: .active)
        await env.store.waitForRefresh(id)
        #expect(await counts(env) == before)
    }
}
