import Foundation
import ESPNClient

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

    func data(from url: URL) async throws -> (Data, URLResponse) {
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
