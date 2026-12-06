import Testing

@testable import CloudSync

struct SyncContactGateTests {
    // P1
    @Test func eachReasonOpensAloneAndNoneMeansClosed() {
        var closed = SyncContactGate()
        #expect(closed.evaluate(cacheHasContent: false) == nil)

        var initial = SyncContactGate()
        initial.note(.initialSync)
        #expect(initial.evaluate(cacheHasContent: false) == .initialSync)

        var signal = SyncContactGate()
        signal.note(.signal)
        #expect(signal.evaluate(cacheHasContent: false) == .signal)

        var cached = SyncContactGate()
        #expect(cached.evaluate(cacheHasContent: true) == .cachedContent)

        var settled = SyncContactGate()
        settled.settled = true
        #expect(settled.evaluate(cacheHasContent: false) == .settled)
    }

    @Test func precedenceIsInitialSyncThenSignalThenCachedThenSettled() {
        var all = SyncContactGate()
        all.note(.signal)
        all.note(.initialSync)
        all.settled = true
        #expect(all.evaluate(cacheHasContent: true) == .initialSync)

        var signalFirst = SyncContactGate()
        signalFirst.note(.initialSync)
        signalFirst.note(.signal)  // never downgrades
        #expect(signalFirst.evaluate(cacheHasContent: false) == .initialSync)

        var signalBeatsCache = SyncContactGate()
        signalBeatsCache.note(.signal)
        signalBeatsCache.settled = true
        #expect(signalBeatsCache.evaluate(cacheHasContent: true) == .signal)

        var cacheBeatsSettled = SyncContactGate()
        cacheBeatsSettled.settled = true
        #expect(cacheBeatsSettled.evaluate(cacheHasContent: true) == .cachedContent)
    }

    @Test func nonSignalReasonsAreNotRecordedAsSignals() {
        var gate = SyncContactGate()
        gate.note(.cachedContent)
        gate.note(.settled)
        #expect(gate.evaluate(cacheHasContent: false) == nil)
    }

    // P2
    @Test func theFirstReasonIsLatchedUntilReset() {
        var gate = SyncContactGate()
        #expect(gate.evaluate(cacheHasContent: true) == .cachedContent)
        #expect(gate.evaluate(cacheHasContent: false) == .cachedContent)
        gate.note(.initialSync)  // a later, stronger signal does not rewrite the latch
        #expect(gate.evaluate(cacheHasContent: false) == .cachedContent)
        #expect(gate.latched == .cachedContent)

        gate.reset(cacheTrusted: true)
        #expect(gate.latched == nil)
        #expect(gate.evaluate(cacheHasContent: false) == nil)
    }

    // P3
    @Test func anUntrustedCacheIgnoresCachedContentButHonorsSignalsAndSettle() {
        var cache = SyncContactGate(cacheTrusted: false)
        #expect(cache.evaluate(cacheHasContent: true) == nil)

        var signal = SyncContactGate(cacheTrusted: false)
        signal.note(.signal)
        #expect(signal.evaluate(cacheHasContent: true) == .signal)

        var settled = SyncContactGate(cacheTrusted: false)
        settled.settled = true
        #expect(settled.evaluate(cacheHasContent: true) == .settled)

        var reset = SyncContactGate()
        _ = reset.evaluate(cacheHasContent: true)
        reset.reset(cacheTrusted: false)
        #expect(reset.cacheTrusted == false)
        #expect(reset.evaluate(cacheHasContent: true) == nil)
    }
}
