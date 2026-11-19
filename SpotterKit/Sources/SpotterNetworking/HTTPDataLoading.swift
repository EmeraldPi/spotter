import Foundation

public protocol HTTPDataLoading: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Downloads to a unique temporary file that the caller owns (and should delete).
    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse)
}

public extension URLRequest {
    static func spotter(_ url: URL, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return request
    }
}
