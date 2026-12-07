import Foundation
import SpotterModels
import Storage
import Testing

@testable import CloudSync

/// The outbound fence is asked for EACH record at send time: a refused record stays queued, untouched, and goes out
/// on a later flush once the fence allows it.
@MainActor
struct SecretsOutboxFenceTests {
    typealias S = SecretFixtures

    private final class Switch: @unchecked Sendable {
        private let lock = NSLock()
        private var open = false
        private var asked: [SourceID] = []
        var isOpen: Bool { get { lock.withLock { open } } set { lock.withLock { open = newValue } } }
        var askedIDs: [SourceID] { lock.withLock { asked } }
        func ask(_ record: SecretRecord) -> Bool {
            lock.withLock {
                asked.append(record.sourceID)
                return open
            }
        }
    }

    @Test func aRefusedRecordStaysQueuedUntouchedAndLeavesOnALaterFlush() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let gate = Switch()
        let outbox = SecretsOutbox(transport: transport, canSend: { gate.ask($0) })
        let source = S.xtream()
        let config = S.stamps(source, at: S.st(10))
        let record = S.live(source, secrets: SourceSecrets(xtreamPassword: "pw"), config: config, stamp: S.st(11))
        await outbox.enqueue(record)

        let refused = await outbox.flush()
        #expect(refused.held == [source.id])
        #expect(refused.flushed == 0 && refused.confirmed.isEmpty)
        #expect(transport.saveCount == 0)  // nothing left the device
        #expect(await outbox.pendingCount == 1)  // and nothing was dropped

        gate.isOpen = true
        let sent = await outbox.flush()
        #expect(sent.held.isEmpty)
        #expect(sent.confirmed[source.id] == record.stamp)
        #expect(transport.saveCount == 1)
        #expect(await outbox.pendingCount == 0)
    }

    @Test func theFenceIsEvaluatedPerRecordAtSendTimeNotAtEnqueueTime() async throws {
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let gate = Switch()
        gate.isOpen = true  // open when the records are queued
        let outbox = SecretsOutbox(transport: transport, canSend: { gate.ask($0) })
        let a = S.xtream(), b = S.xtream()
        await outbox.enqueue(S.live(a, secrets: SourceSecrets(xtreamPassword: "a"), config: S.stamps(a, at: S.st(10)), stamp: S.st(11)))
        await outbox.enqueue(S.live(b, secrets: SourceSecrets(xtreamPassword: "b"), config: S.stamps(b, at: S.st(10)), stamp: S.st(12)))
        gate.isOpen = false  // closes before the flush (an account switch parked in between)
        let result = await outbox.flush()
        #expect(Set(result.held) == [a.id, b.id])
        #expect(transport.saveCount == 0)
        #expect(Set(gate.askedIDs) == [a.id, b.id])  // asked for each record
    }
}
