import Foundation
import Synchronization
import SpotterNetworking

/// Removes every subdirectory of `work` (so the guide's per-URL directory vanishes) and then serves a 200 stream
/// of `body`, counting `cancel()` calls.
final class WorkDirectoryRemovingLoader: HTTPDataLoading, Sendable {
    private let work: URL
    private let body: Data
    private let cancels = Mutex(0)

    init(work: URL, body: Data) {
        self.work = work
        self.body = body
    }

    var cancelCount: Int { cancels.withLock { $0 } }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.unsupportedURL) }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: work.path(percentEncoded: false))) ?? []
        for name in names { try? FileManager.default.removeItem(at: work.appending(path: name)) }
        let stream = HTTPByteStream(chunks: [body], onCancel: { [self] in cancels.withLock { $0 += 1 } })
        return (stream, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
