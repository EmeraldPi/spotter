import Foundation
import ESPNClient
import SpotterNetworking

/// Maps a URL substring to a canned response (first match wins) and records every requested URL.
actor StubLoader: HTTPDataLoading {
    enum Reply: Sendable {
        case ok(Data, status: Int)
        case failure
    }

    private let rules: [(substring: String, reply: Reply)]
    private(set) var requested: [URL] = []

    init(_ rules: [(String, Reply)]) {
        self.rules = rules.map { (substring: $0.0, reply: $0.1) }
    }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        requested.append(url)
        guard let rule = rules.first(where: { url.absoluteString.contains($0.substring) }) else {
            throw URLError(.badURL)
        }
        switch rule.reply {
        case .failure:
            throw URLError(.notConnectedToInternet)
        case .ok(let data, let status):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (data, response)
        }
    }
}
