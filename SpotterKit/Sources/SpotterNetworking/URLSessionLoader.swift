import Foundation

public struct URLSessionLoader: HTTPDataLoading {
    private let session: URLSession
    private let userAgent: String

    public static let defaultUserAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return "Spotter/\(version ?? "dev")"
    }()

    /// Ephemeral session with no URL cache and no cookie handling.
    public static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(configuration: configuration)
    }

    public init(session: URLSession = URLSessionLoader.makeSession(), userAgent: String = URLSessionLoader.defaultUserAgent) {
        self.session = session
        self.userAgent = userAgent
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: prepared(request))
        guard let http = response as? HTTPURLResponse else { throw HTTPError.notHTTP }
        return (data, http)
    }

    public func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) {
        let (tempURL, response) = try await session.download(for: prepared(request))
        // The system deletes its file once this call returns; move it somewhere we own.
        let owned = FileManager.default.temporaryDirectory.appending(path: "spotter-\(UUID().uuidString).download")
        try FileManager.default.moveItem(at: tempURL, to: owned)
        guard let http = response as? HTTPURLResponse else {
            try? FileManager.default.removeItem(at: owned)
            throw HTTPError.notHTTP
        }
        return (owned, http)
    }

    public func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: prepared(request))
        guard let http = response as? HTTPURLResponse else { throw HTTPError.notHTTP }
        let stream = AsyncThrowingStream<Data, any Error> { continuation in
            let task = Task {
                do {
                    var batch = Data()
                    batch.reserveCapacity(Self.batchSize)
                    for try await byte in bytes {
                        batch.append(byte)
                        if batch.count >= Self.batchSize {
                            continuation.yield(batch)
                            batch = Data()
                            batch.reserveCapacity(Self.batchSize)
                        }
                    }
                    if !batch.isEmpty { continuation.yield(batch) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return (HTTPByteStream(stream), http)
    }

    private static let batchSize = 64 * 1024

    private func prepared(_ request: URLRequest) -> URLRequest {
        var request = request
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.httpShouldHandleCookies = false
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        return request
    }
}
