import Foundation
import SpotterNetworking

/// Serves one playlist body via `bytes` only; records whether `download` was used and the work directory's
/// contents while the body streams.
actor ProbeLoader: HTTPDataLoading {
    private let body: Data
    private let probe: URL
    private(set) var downloadCalled = false
    private(set) var listings: [[String]] = []

    init(body: Data, probing probe: URL) {
        self.body = body
        self.probe = probe
    }

    private func list() {
        listings.append((try? FileManager.default.contentsOfDirectory(atPath: probe.path(percentEncoded: false))) ?? ["<unreadable>"])
    }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) {
        downloadCalled = true
        throw URLError(.unsupportedURL)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.badURL) }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        list()
        let probe = self
        let body = self.body
        let stream = AsyncThrowingStream<Data, any Error> { continuation in
            Task {
                var index = 0
                while index < body.count {
                    let end = min(index + 50, body.count)
                    continuation.yield(body[index..<end])
                    await probe.list()
                    index = end
                    await Task.yield()
                }
                continuation.finish()
            }
        }
        return (HTTPByteStream(stream), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
