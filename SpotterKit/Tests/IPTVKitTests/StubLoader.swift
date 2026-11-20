import Foundation
import SpotterNetworking

/// Maps a URL substring to a canned response (first match wins) and records every requested URL.
/// A `.queue` reply is consumed in order (the last entry repeats once the queue runs out), for retry tests.
actor StubLoader: HTTPDataLoading {
    indirect enum Reply: Sendable {
        case ok(Data, status: Int)
        case failure
        case queue([Reply])
    }

    private var rules: [(substring: String, reply: Reply)]
    private let chunkSize: Int
    private(set) var requested: [URL] = []

    init(_ rules: [(String, Reply)], chunkSize: Int = 4_096) {
        self.rules = rules.map { (substring: $0.0, reply: $0.1) }
        self.chunkSize = chunkSize
    }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }

    private func nextReply(for request: URLRequest) throws -> (URL, Reply) {
        guard let url = request.url else { throw URLError(.badURL) }
        requested.append(url)
        guard let index = rules.firstIndex(where: { url.absoluteString.contains($0.substring) }) else {
            throw URLError(.badURL)
        }
        var reply = rules[index].reply
        if case .queue(var replies) = reply {
            reply = replies.count > 1 ? replies.removeFirst() : (replies.first ?? .failure)
            rules[index].reply = .queue(replies)
        }
        return (url, reply)
    }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        let (url, reply) = try nextReply(for: request)
        switch reply {
        case .failure, .queue:
            throw URLError(.notConnectedToInternet)
        case .ok(let data, let status):
            let chunks = stride(from: 0, to: data.count, by: chunkSize).map { Data(data[$0..<min($0 + chunkSize, data.count)]) }
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (HTTPByteStream(chunks: chunks), response)
        }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (url, reply) = try nextReply(for: request)
        switch reply {
        case .failure, .queue:
            throw URLError(.notConnectedToInternet)
        case .ok(let data, let status):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (data, response)
        }
    }
}
