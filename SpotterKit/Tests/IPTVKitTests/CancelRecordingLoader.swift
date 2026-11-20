import Foundation
import Synchronization
import SpotterNetworking

/// Serves `bytes(for:)` replies (consumed in order per URL substring; the last repeats) and records every
/// stream `cancel()` by the request URL it belongs to.
final class CancelRecordingLoader: HTTPDataLoading, Sendable {
    struct Reply: Sendable {
        var chunks: [Data]
        var status = 200
    }

    private struct State {
        var rules: [(substring: String, replies: [Reply])]
        var cancelled: [String] = []
    }
    private let state: Mutex<State>

    init(_ rules: [(String, [Reply])]) {
        state = Mutex(State(rules: rules.map { (substring: $0.0, replies: $0.1) }))
    }

    var cancelledURLs: [String] { state.withLock { $0.cancelled } }
    var cancelCount: Int { cancelledURLs.count }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) { throw URLError(.unsupportedURL) }
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.unsupportedURL) }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        let url = request.url!
        let reply: Reply = try state.withLock { state in
            guard let index = state.rules.firstIndex(where: { url.absoluteString.contains($0.substring) }) else { throw URLError(.badURL) }
            var replies = state.rules[index].replies
            let reply = replies.count > 1 ? replies.removeFirst() : replies[0]
            state.rules[index].replies = replies
            return reply
        }
        let key = url.absoluteString
        let stream = HTTPByteStream(chunks: reply.chunks, onCancel: { [self] in state.withLock { $0.cancelled.append(key) } })
        return (stream, HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: nil)!)
    }
}
