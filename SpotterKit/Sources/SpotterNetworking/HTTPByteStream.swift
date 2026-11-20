import Foundation

/// A response body delivered as chunks of bytes, never touching disk.
///
/// Pull-driven: nothing is read from the underlying source until the consumer asks for the next chunk,
/// so a slow consumer applies backpressure to the network. Cancelling the consuming task cancels the read.
public struct HTTPByteStream: AsyncSequence, Sendable {
    public typealias Element = Data

    private let makeNext: @Sendable () -> (() async throws -> Data?)
    private let onCancel: @Sendable () -> Void

    /// Stops the underlying transfer (if the source supports it). Safe to call more than once.
    /// The same hook runs when the task consuming the stream is cancelled mid-read.
    public func cancel() { onCancel() }

    /// Batches `source` into chunks of up to `batchSize` bytes, reading only when a chunk is requested.
    public init<Source: AsyncSequence & Sendable>(
        batching source: Source, batchSize: Int = 64 * 1024, onCancel: @escaping @Sendable () -> Void = {}
    )
    where Source.Element == UInt8 {
        precondition(batchSize > 0, "batchSize must be positive")
        self.onCancel = onCancel
        makeNext = {
            var iterator = source.makeAsyncIterator()
            return {
                var batch = Data()
                batch.reserveCapacity(batchSize)
                while batch.count < batchSize, let byte = try await iterator.next() {
                    batch.append(byte)
                }
                return batch.isEmpty ? nil : batch
            }
        }
    }

    /// Wraps an existing chunk stream (tests and stubs).
    public init(_ stream: AsyncThrowingStream<Data, any Error>, onCancel: @escaping @Sendable () -> Void = {}) {
        self.onCancel = onCancel
        makeNext = {
            var iterator = stream.makeAsyncIterator()
            return { try await iterator.next() }
        }
    }

    /// A finished stream over fixed chunks (tests and stubs); `failure` is thrown after the last chunk.
    public init(chunks: [Data], failure: (any Error)? = nil, onCancel: @escaping @Sendable () -> Void = {}) {
        self.onCancel = onCancel
        makeNext = {
            var index = 0
            var failed = false
            return {
                if index < chunks.count {
                    defer { index += 1 }
                    return chunks[index]
                }
                if let failure, !failed {
                    failed = true
                    throw failure
                }
                return nil
            }
        }
    }

    public struct Iterator: AsyncIteratorProtocol {
        fileprivate let nextChunk: () async throws -> Data?
        fileprivate let onCancel: @Sendable () -> Void
        public mutating func next() async throws -> Data? {
            // Single consumer: the pull never runs concurrently with itself.
            nonisolated(unsafe) let nextChunk = nextChunk
            let onCancel = onCancel
            return try await withTaskCancellationHandler { try await nextChunk() } onCancel: { onCancel() }
        }
    }

    public func makeAsyncIterator() -> Iterator { Iterator(nextChunk: makeNext(), onCancel: onCancel) }
}
