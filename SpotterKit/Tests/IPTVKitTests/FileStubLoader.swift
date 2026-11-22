import Foundation
import SpotterNetworking

/// Serves fixture files and bodies through `bytes(for:)` (7 KB chunks) and `data(for:)`; first URL-substring match wins.
actor FileStubLoader: HTTPDataLoading {
    enum Reply: Sendable {
        case file(URL, status: Int)
        case body(Data, status: Int)
        /// Like `.body`, with response headers (and a Content-Length that need not match the body).
        case bodyWithHeaders(Data, status: Int, headers: [String: String])
        /// Streams `chunks`, then throws `failure` mid-body (via `bytes` only).
        case stream([Data], failure: URLError)
        case failure
    }

    private let rules: [(substring: String, reply: Reply)]
    private(set) var requested: [URL] = []
    private(set) var requests: [URLRequest] = []

    init(_ rules: [(String, Reply)]) {
        self.rules = rules.map { (substring: $0.0, reply: $0.1) }
    }

    private func reply(for request: URLRequest) throws -> (URL, Reply) {
        guard let url = request.url else { throw URLError(.badURL) }
        requested.append(url)
        requests.append(request)
        guard let rule = rules.first(where: { url.absoluteString.contains($0.substring) }) else { throw URLError(.badURL) }
        return (url, rule.reply)
    }

    /// Streams the reply in 7 KB chunks; never writes a file.
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        let (url, reply) = try reply(for: request)
        let data: Data
        let status: Int
        switch reply {
        case .failure: throw URLError(.notConnectedToInternet)
        case .stream(let chunks, let failure):
            return (HTTPByteStream(chunks: chunks, failure: failure), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        case .file(let source, let code): data = try Data(contentsOf: source); status = code
        case .body(let body, let code): data = body; status = code
        case .bodyWithHeaders(let body, let code, let headers):
            let chunks = stride(from: 0, to: body.count, by: 7_000).map { body[$0..<min($0 + 7_000, body.count)] }
            return (HTTPByteStream(chunks: chunks), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: headers)!)
        }
        let chunks = stride(from: 0, to: data.count, by: 7_000).map { data[$0..<min($0 + 7_000, data.count)] }
        return (HTTPByteStream(chunks: chunks), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (url, reply) = try reply(for: request)
        switch reply {
        case .failure, .stream:
            throw URLError(.notConnectedToInternet)
        case .file(let source, let status):
            return (try Data(contentsOf: source), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        case .body(let data, let status), .bodyWithHeaders(let data, let status, _):
            return (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }
}
