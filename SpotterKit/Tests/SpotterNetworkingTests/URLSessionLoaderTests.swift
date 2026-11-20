import Foundation
import Testing

@testable import SpotterNetworking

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

    @Test func plainRequestGetsNoCachePolicy() async throws {
        let loader = makeLoader()
        _ = try await loader.data(for: URLRequest(url: url))
        let captured = try #require(CapturingProtocol.lastRequest)
        #expect(captured.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData)
        #expect(captured.httpShouldHandleCookies == false)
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

    @Test func bytesStreamsBodyWithPreparedRequestAndNoFile() async throws {
        let loader = makeLoader()
        let (stream, response) = try await loader.bytes(for: .spotter(url, timeout: 10))
        var received = Data()
        for try await chunk in stream { received.append(chunk) }
        #expect(response.statusCode == 200)
        #expect(received == CapturingProtocol.body)
        let captured = try #require(CapturingProtocol.lastRequest)
        #expect(captured.value(forHTTPHeaderField: "User-Agent") == "Spotter/test")
        #expect(captured.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData)
        #expect(captured.httpShouldHandleCookies == false)
    }

    @Test func cancellingABytesStreamStopsTheTransfer() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HangingProtocol.self]
        let loader = URLSessionLoader(session: URLSession(configuration: configuration), userAgent: "Spotter/test")
        let (stream, _) = try await loader.bytes(for: .spotter(url, timeout: 10))
        #expect(!HangingProtocol.stopped.withLock { $0 })
        stream.cancel()
        for _ in 0..<200 where !HangingProtocol.stopped.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(HangingProtocol.stopped.withLock { $0 })
    }
}
