import Foundation
import SpotterNetworking

/// Serves fixture files for `download(for:)` and bodies for `data(for:)`; first URL-substring match wins.
actor FileStubLoader: HTTPDataLoading {
    enum Reply: Sendable {
        case file(URL, status: Int)
        case body(Data, status: Int)
        case failure
    }

    private let rules: [(substring: String, reply: Reply)]
    private(set) var requested: [URL] = []

    init(_ rules: [(String, Reply)]) {
        self.rules = rules.map { (substring: $0.0, reply: $0.1) }
    }

    private func reply(for request: URLRequest) throws -> (URL, Reply) {
        guard let url = request.url else { throw URLError(.badURL) }
        requested.append(url)
        guard let rule = rules.first(where: { url.absoluteString.contains($0.substring) }) else { throw URLError(.badURL) }
        return (url, rule.reply)
    }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) {
        let (url, reply) = try reply(for: request)
        switch reply {
        case .failure:
            throw URLError(.notConnectedToInternet)
        case .file(let source, let status):
            let owned = FileManager.default.temporaryDirectory.appending(path: "stub-\(UUID().uuidString).download")
            try FileManager.default.copyItem(at: source, to: owned)
            return (owned, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        case .body(let data, let status):
            let owned = FileManager.default.temporaryDirectory.appending(path: "stub-\(UUID().uuidString).download")
            try data.write(to: owned)
            return (owned, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (url, reply) = try reply(for: request)
        switch reply {
        case .failure:
            throw URLError(.notConnectedToInternet)
        case .file(let source, let status):
            return (try Data(contentsOf: source), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        case .body(let data, let status):
            return (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }
}
