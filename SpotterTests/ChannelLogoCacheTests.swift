import Foundation
import SpotterNetworking
import Testing
import UIKit
@testable import Spotter

private actor StubLogoLoader: HTTPDataLoading {
    private(set) var requested: [URL] = []
    private let status: Int
    private let body: Data
    private let delay: Duration

    init(status: Int = 200, body: Data = StubLogoLoader.png, delay: Duration = .milliseconds(100)) {
        self.status = status
        self.body = body
        self.delay = delay
    }

    static let png: Data = {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        return renderer.pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }()

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if let url = request.url { requested.append(url) }
        try await Task.sleep(for: delay)
        let response = HTTPURLResponse(
            url: request.url ?? URL(fileURLWithPath: "/"), statusCode: status, httpVersion: nil, headerFields: nil)
        return (body, response ?? HTTPURLResponse())
    }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) { throw HTTPError.notHTTP }
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) { throw HTTPError.notHTTP }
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
}
