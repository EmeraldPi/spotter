import Foundation
import Synchronization

/// Answers with headers and one chunk, then never finishes; records when the transfer is stopped.
final class HangingProtocol: URLProtocol, @unchecked Sendable {
    static let stopped = Mutex(false)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.stopped.withLock { $0 = false }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(count: 256 * 1024))
    }
    override func stopLoading() { Self.stopped.withLock { $0 = true } }
}
