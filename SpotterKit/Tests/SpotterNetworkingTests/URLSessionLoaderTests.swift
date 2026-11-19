import Foundation
import Testing

@testable import SpotterNetworking

final class CapturingProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var body = Data("hello".utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct URLSessionLoaderTests {
    private func makeLoader(userAgent: String = "Spotter/test") -> URLSessionLoader {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CapturingProtocol.self]
        return URLSessionLoader(session: URLSession(configuration: configuration), userAgent: userAgent)
    }

    private let url = URL(string: "http://example.com/x")!

    @Test func setsUserAgentAndTimeout() async throws {
        let loader = makeLoader()
        _ = try await loader.data(for: .spotter(url, timeout: 20))
        let captured = try #require(CapturingProtocol.lastRequest)
        #expect(captured.value(forHTTPHeaderField: "User-Agent") == "Spotter/test")
        #expect(captured.timeoutInterval == 20)
        #expect(captured.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData)
    }

    @Test func defaultSessionHasNoCacheOrCookies() {
        let configuration = URLSessionLoader.makeSession().configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.httpShouldSetCookies == false)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalAndRemoteCacheData)
    }

    @Test func callerUserAgentWins() async throws {
        let loader = makeLoader()
        var request = URLRequest.spotter(url, timeout: 10)
        request.setValue("Custom/1", forHTTPHeaderField: "User-Agent")
        _ = try await loader.data(for: request)
        #expect(CapturingProtocol.lastRequest?.value(forHTTPHeaderField: "User-Agent") == "Custom/1")
    }

    @Test func defaultUserAgentHasSpotterPrefix() {
        #expect(URLSessionLoader.defaultUserAgent.hasPrefix("Spotter/"))
    }

    @Test func downloadMovesFileToCallerOwnedURL() async throws {
        let loader = makeLoader()
        let (file, response) = try await loader.download(for: .spotter(url, timeout: 10))
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(response.statusCode == 200)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(try Data(contentsOf: file) == CapturingProtocol.body)
    }
}
