import Foundation

/// A response body delivered as chunks of bytes, never touching disk.
public struct HTTPByteStream: AsyncSequence, Sendable {
    public typealias Element = Data
    private let stream: AsyncThrowingStream<Data, any Error>

    public init(_ stream: AsyncThrowingStream<Data, any Error>) {
        self.stream = stream
    }

    /// A finished stream over fixed chunks (tests and stubs).
    public init(chunks: [Data], failure: (any Error)? = nil) {
        self.stream = AsyncThrowingStream { continuation in
            for chunk in chunks { continuation.yield(chunk) }
            continuation.finish(throwing: failure)
        }
    }

    public func makeAsyncIterator() -> AsyncThrowingStream<Data, any Error>.Iterator {
        stream.makeAsyncIterator()
    }
}
