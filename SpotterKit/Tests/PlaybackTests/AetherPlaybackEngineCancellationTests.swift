import Foundation
import SpotterModels
import Testing
@testable import Playback

/// The adapter is constructed with an engine factory that never builds an AetherEngine.
@MainActor
struct AetherPlaybackEngineCancellationTests {
    private final class Counter { var made = 0 }

    @Test func loadCancelledBeforeItStartsCreatesNoEngine() async {
        let counter = Counter()
        let adapter = AetherPlaybackEngine(logTag: "t") {
            counter.made += 1
            throw URLError(.unknown)
        }
        let candidate = PlaybackFixtures.candidate("a")
        let task = Task { @MainActor in
            try await adapter.load(candidate, role: .primary, autoplay: true, attemptID: UUID())
        }
        task.cancel()
        var cancelled = false
        do { try await task.value } catch is CancellationError { cancelled = true } catch {}
        #expect(cancelled)
        #expect(counter.made == 0)
        #expect(adapter.surfaceEngine == nil)
    }

    @Test func unprotectableURLIsRefusedBeforeAnyEngineIsCreated() async {
        let counter = Counter()
        let adapter = AetherPlaybackEngine(logTag: "t") {
            counter.made += 1
            throw URLError(.unknown)
        }
        let channel = PlaybackFixtures.channel("a")
        // Short username beside a password cannot be protected.
        let candidate = PlaybackCandidate(
            channel: Channel(
                id: channel.id, sourceID: channel.sourceID, name: "n", normalizedName: "n",
                streamURL: URL(string: "https://ab:cd@h.example.invalid/c.ts")!),
            sourceName: "S")
        var problem: PlaybackProblem?
        do { try await adapter.load(candidate, role: .primary, autoplay: true, attemptID: UUID()) } catch {
            problem = error as? PlaybackProblem
        }
        #expect(problem == .unsupported)
        #expect(counter.made == 0)
    }
}
