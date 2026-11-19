import Foundation
import SpotterNetworking

/// `download` suspends until cancelled (then throws `CancellationError`).
actor SuspendingLoader: HTTPDataLoading {
    private(set) var callCount = 0
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    func waitUntilStarted() async {
        if callCount > 0 { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) {
        callCount += 1
        startWaiters.forEach { $0.resume() }
        startWaiters = []
        try await Task.sleep(for: .seconds(60))
        throw URLError(.timedOut)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.badURL) }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        callCount += 1
        startWaiters.forEach { $0.resume() }
        startWaiters = []
        try await Task.sleep(for: .seconds(60))
        throw URLError(.timedOut)
    }
}

/// Reports a 200 download whose file doesn't exist, so moving it into the work directory fails.
struct MissingFileLoader: HTTPDataLoading {
    let file: URL

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) {
        (file, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.badURL) }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) { throw URLError(.badURL) }
}

/// `data` suspends on the categories request until cancelled; records every requested URL.
actor CategoriesSuspendingLoader: HTTPDataLoading {
    private(set) var requested: [URL] = []
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    func waitUntilStarted() async {
        if !requested.isEmpty { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) { throw URLError(.badURL) }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) { throw URLError(.badURL) }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        requested.append(url)
        startWaiters.forEach { $0.resume() }
        startWaiters = []
        if url.absoluteString.contains("get_live_categories") {
            try await Task.sleep(for: .seconds(60))
        }
        return (Data("[]".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
