import Foundation

public protocol HTTPDataLoading: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Streams the body in chunks; the only way to fetch a body whose URL or content may carry credentials.
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse)
}

public extension URLRequest {
    static func spotter(_ url: URL, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return request
    }
}
