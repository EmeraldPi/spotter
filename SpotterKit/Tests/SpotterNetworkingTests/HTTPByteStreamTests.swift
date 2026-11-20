import Foundation
import Testing

@testable import SpotterNetworking

/// Counts how many bytes have been pulled from it.
private actor ReadCounter {
    private(set) var reads = 0
    func bump() { reads += 1 }
}

private struct CountingSource: AsyncSequence, Sendable {
    typealias Element = UInt8
    let total: Int
    let counter: ReadCounter

    struct Iterator: AsyncIteratorProtocol {
        let total: Int
        let counter: ReadCounter
        var index = 0
        mutating func next() async throws -> UInt8? {
            guard index < total else { return nil }
            index += 1
            await counter.bump()
            return UInt8(truncatingIfNeeded: index)
        }
    }

    func makeAsyncIterator() -> Iterator { Iterator(total: total, counter: counter) }
}

/// Never ends: each byte takes a moment, and the sleep throws when the reader is cancelled.
private struct EndlessSource: AsyncSequence, Sendable {
    typealias Element = UInt8
    let counter: ReadCounter

    struct Iterator: AsyncIteratorProtocol {
        let counter: ReadCounter
        mutating func next() async throws -> UInt8? {
            try await Task.sleep(for: .milliseconds(1))
            await counter.bump()
            return 0
        }
    }

    func makeAsyncIterator() -> Iterator { Iterator(counter: counter) }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false
    var isRaised: Bool { lock.withLock { raised } }
    func raise() { lock.withLock { raised = true } }
}

@Suite struct HTTPByteStreamTests {
    @Test func batchSizeMustBePositive() async {
        await #expect(processExitsWith: .failure) {
            _ = HTTPByteStream(batching: AsyncStream<UInt8> { $0.finish() }, batchSize: 0)
        }
    }

    @Test func bytesStreamIsPullDriven() async throws {
        let counter = ReadCounter()
        let stream = HTTPByteStream(batching: CountingSource(total: 1_000_000, counter: counter), batchSize: 100)
        var iterator = stream.makeAsyncIterator()
        let first = try #require(try await iterator.next())
        #expect(first.count == 100)
        for _ in 0..<500 { await Task.yield() }
        // Only the requested batch (plus at most one look-ahead batch) has been read.
        #expect(await counter.reads <= 200)
        let second = try #require(try await iterator.next())
        #expect(second.count == 100)
        #expect(await counter.reads <= 300)
    }

    @Test func batchesCoverAllBytesInOrderAndEndWithRemainder() async throws {
        let counter = ReadCounter()
        let stream = HTTPByteStream(batching: CountingSource(total: 250, counter: counter), batchSize: 100)
        var sizes: [Int] = []
        var all = Data()
        for try await chunk in stream {
            sizes.append(chunk.count)
            all.append(chunk)
        }
        #expect(sizes == [100, 100, 50])
        #expect(all == Data((1...250).map { UInt8(truncatingIfNeeded: $0) }))
    }

    @Test func bytesStreamCancellationStopsReading() async throws {
        let counter = ReadCounter()
        let stream = HTTPByteStream(batching: EndlessSource(counter: counter), batchSize: 1_000_000)
        let task = Task { () -> Bool in
            do {
                for try await _ in stream {}
                return false
            } catch {
                return true
            }
        }
        while await counter.reads < 3 { await Task.yield() }
        task.cancel()
        #expect(await task.value)
        let atCancel = await counter.reads
        try await Task.sleep(for: .milliseconds(50))
        #expect(await counter.reads <= atCancel + 1)
    }

    @Test func cancelInvokesOnCancel() {
        let flag = Flag()
        let stream = HTTPByteStream(
            batching: CountingSource(total: 10, counter: ReadCounter()), onCancel: { flag.raise() })
        #expect(!flag.isRaised)
        stream.cancel()
        #expect(flag.isRaised)
    }

    @Test func taskCancellationDuringReadInvokesOnCancel() async throws {
        let counter = ReadCounter()
        let flag = Flag()
        let stream = HTTPByteStream(
            batching: EndlessSource(counter: counter), batchSize: 1_000_000, onCancel: { flag.raise() })
        let task = Task { for try await _ in stream {} }
        while await counter.reads < 3 { await Task.yield() }
        task.cancel()
        _ = try? await task.value
        #expect(flag.isRaised)
    }

    @Test func streamsWithoutHookCanStillBeCancelled() {
        HTTPByteStream(chunks: [Data([1])]).cancel()
    }
}
