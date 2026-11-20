import Foundation

/// A response body delivered as chunks of bytes, never touching disk.
///
/// Pull-driven: nothing is read from the underlying source until the consumer asks for the next chunk,
/// so a slow consumer applies backpressure to the network. Cancelling the consuming task cancels the read.
public struct HTTPByteStream: AsyncSequence, Sendable {
    public typealias Element = Data

    private let makeNext: @Sendable () -> (() async throws -> Data?)

    /// Batches `source` into chunks of up to `batchSize` bytes, reading only when a chunk is requested.
    public init<Source: AsyncSequence & Sendable>(batching source: Source, batchSize: Int = 64 * 1024)
    where Source.Element == UInt8 {
        precondition(batchSize > 0, "batchSize must be positive")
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
    public init(_ stream: AsyncThrowingStream<Data, any Error>) {
        makeNext = {
            var iterator = stream.makeAsyncIterator()
            return { try await iterator.next() }
        }
    }

    /// A finished stream over fixed chunks (tests and stubs); `failure` is thrown after the last chunk.
    public init(chunks: [Data], failure: (any Error)? = nil) {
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
        public mutating func next() async throws -> Data? { try await nextChunk() }
    }

    public func makeAsyncIterator() -> Iterator { Iterator(nextChunk: makeNext()) }
}
