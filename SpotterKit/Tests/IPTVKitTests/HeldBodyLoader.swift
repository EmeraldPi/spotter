import Foundation
import SpotterNetworking

/// Answers `bytes` with headers at once and a body the test feeds by hand; `data` always fails.
actor HeldBodyLoader: HTTPDataLoading {
    private(set) var byteCalls = 0
    private var continuation: AsyncThrowingStream<Data, any Error>.Continuation?

    func feed(_ data: Data) { continuation?.yield(data) }
    func finish() { continuation?.finish() }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) { throw URLError(.badURL) }
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.badURL) }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        byteCalls += 1
        let (stream, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
        self.continuation = continuation
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (HTTPByteStream(stream), response)
    }
}
