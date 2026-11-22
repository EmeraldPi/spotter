import Foundation
import Synchronization
import SpotterNetworking

/// Serves `bytes(for:)` replies (consumed in order per URL substring; the last repeats) and records every
/// stream `cancel()` by the request URL it belongs to.
final class CancelRecordingLoader: HTTPDataLoading, Sendable {
    struct Reply: Sendable {
        var chunks: [Data]
        var status = 200
        /// Thrown after the last chunk (when not `hangs`).
        var failure: (any Error)?
        /// After the chunks, the next pull calls `onHang` and then suspends until the task is cancelled.
        var hangs = false
        var onHang: (@Sendable () -> Void)?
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
        let onCancel: @Sendable () -> Void = { [self] in state.withLock { $0.cancelled.append(key) } }
        let stream: HTTPByteStream
        if reply.hangs {
            let index = Mutex(0)
            let chunks = reply.chunks
            let onHang = reply.onHang
            stream = HTTPByteStream(AsyncThrowingStream<Data, any Error> {
                let next = index.withLock { value -> Int in defer { value += 1 }; return value }
                if next < chunks.count { return chunks[next] }
                onHang?()
                try await Task.sleep(for: .seconds(60))
                return nil
            }, onCancel: onCancel)
        } else {
            stream = HTTPByteStream(chunks: reply.chunks, failure: reply.failure, onCancel: onCancel)
        }
        return (stream, HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: nil)!)
    }
}
