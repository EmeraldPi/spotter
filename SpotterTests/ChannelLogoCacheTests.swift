import Foundation
import SpotterNetworking
import Testing
import UIKit
@testable import Spotter

private final class PullCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func increment() { lock.withLock { value += 1 } }
}

private actor StubLogoLoader: HTTPDataLoading {
    private(set) var requested: [URL] = []
    private let status: Int
    private let body: Data
    private let delay: Duration
    private let chunkSize: Int
    private let declaredLength: Int?
    nonisolated let pulls = PullCounter()
    nonisolated let cancels = PullCounter()

    init(
        status: Int = 200, body: Data = StubLogoLoader.png, delay: Duration = .milliseconds(100),
        chunkSize: Int = 64 * 1024, declaredLength: Int? = nil
    ) {
        self.status = status
        self.body = body
        self.delay = delay
        self.chunkSize = chunkSize
        self.declaredLength = declaredLength
    }

    static let png: Data = {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        return renderer.pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }()

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw HTTPError.notHTTP }
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        guard let url = request.url else { throw HTTPError.notHTTP }
        requested.append(url)
        try await Task.sleep(for: delay)
        let length = declaredLength ?? body.count
        let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Length": String(length)])!
        let body = body, chunkSize = chunkSize, pulls = pulls, cancels = cancels
        let position = PullCounter()
        let stream = AsyncThrowingStream<Data, any Error> {
            pulls.increment()
            let start = position.count * chunkSize
            position.increment()
            guard start < body.count else { return nil }
            return body.subdata(in: start..<min(start + chunkSize, body.count))
        }
        return (HTTPByteStream(stream, onCancel: { cancels.increment() }), response)
    }
}

struct ChannelLogoCacheTests {
    private let url = URL(string: "https://logos.example.com/espn.png")!

    @Test func concurrentRequestsShareOneLoad() async {
        let loader = StubLogoLoader()
        let cache = ChannelLogoCache(loader: loader)
        async let first = cache.image(for: url)
        async let second = cache.image(for: url)
        let results = await (first, second)
        #expect(results.0 != nil)
        #expect(results.1 != nil)
        #expect(await loader.requested.count == 1)
        // A later request is served from memory.
        #expect(await cache.image(for: url) != nil)
        #expect(await loader.requested.count == 1)
    }

    /// Playlists often point at posters; rows show about 40 points.
    @Test func largeLogosAreShrunkAndSmallOnesKept() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let poster = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 500), format: format).pngData { context in
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 500))
        }
        let large = try #require(await ChannelLogoCache(loader: StubLogoLoader(body: poster)).image(for: url)?.cgImage)
        #expect(large.width == ChannelLogoCache.maxPixels)
        #expect(large.height == ChannelLogoCache.maxPixels / 2)
        let icon = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 32), format: format).pngData { context in
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 32))
        }
        let small = try #require(await ChannelLogoCache(loader: StubLogoLoader(body: icon)).image(for: url)?.cgImage)
        #expect(small.width == 64 && small.height == 32)
    }

    @Test func nonSuccessStatusIsNilAndNotRetried() async {
        let loader = StubLogoLoader(status: 404)
        let cache = ChannelLogoCache(loader: loader)
        #expect(await cache.image(for: url) == nil)
        #expect(await cache.image(for: url) == nil)
        #expect(await loader.requested.count == 1)
    }

    @Test func nonHTTPSchemeIsNilWithoutLoading() async {
        let loader = StubLogoLoader()
        let cache = ChannelLogoCache(loader: loader)
        #expect(await cache.image(for: URL(string: "file:///etc/hosts")!) == nil)
        #expect(await cache.image(for: URL(string: "ftp://example.com/a.png")!) == nil)
        #expect(await loader.requested.isEmpty)
    }

    @Test func badStatusCancelsTheTransfer() async {
        let loader = StubLogoLoader(status: 500)
        let cache = ChannelLogoCache(loader: loader)
        #expect(await cache.image(for: url) == nil)
        #expect(loader.cancels.count >= 1)
    }

    @Test func oversizedBodyIsNil() async {
        let loader = StubLogoLoader(body: Data(count: 1_048_577))
        let cache = ChannelLogoCache(loader: loader)
        #expect(await cache.image(for: url) == nil)
    }

    @Test func undecodableBodyIsNil() async {
        let loader = StubLogoLoader(body: Data("not an image".utf8))
        let cache = ChannelLogoCache(loader: loader)
        #expect(await cache.image(for: url) == nil)
    }

    @Test func oversizedStreamIsAbandonedEarly() async {
        let loader = StubLogoLoader(body: Data(count: 50_000_000), delay: .zero)
        let cache = ChannelLogoCache(loader: loader)
        #expect(await cache.image(for: url) == nil)
        #expect(loader.pulls.count <= 1_048_576 / (64 * 1024) + 1)
        #expect(loader.cancels.count >= 1)
    }

    @Test func declaredLengthOverCapIsRejectedWithoutReading() async {
        let loader = StubLogoLoader(delay: .zero, declaredLength: 5_000_000)
        let cache = ChannelLogoCache(loader: loader)
        #expect(await cache.image(for: url) == nil)
        #expect(loader.pulls.count == 0)
        #expect(loader.cancels.count >= 1)
    }
}

@MainActor
struct ChannelLogoViewTests {
    private let a = URL(string: "https://example.com/a.png")!
    private let b = URL(string: "https://example.com/b.png")!

    @Test func loadedImageShowsOnlyForItsOwnURL() {
        let loaded = ChannelLogoView.Loaded(url: a, image: UIImage())
        #expect(ChannelLogoView.image(in: loaded, for: a) != nil)
        #expect(ChannelLogoView.image(in: loaded, for: b) == nil)
        #expect(ChannelLogoView.image(in: loaded, for: nil) == nil)
        #expect(ChannelLogoView.image(in: nil, for: a) == nil)
    }

    @Test func resultIsAssignedOnlyWhileStillCurrent() {
        #expect(ChannelLogoView.shouldAssign(requested: a, current: a, isCancelled: false))
        #expect(!ChannelLogoView.shouldAssign(requested: a, current: b, isCancelled: false))
        #expect(!ChannelLogoView.shouldAssign(requested: a, current: nil, isCancelled: false))
        #expect(!ChannelLogoView.shouldAssign(requested: a, current: a, isCancelled: true))
    }
}
