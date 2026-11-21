import Foundation
import SpotterNetworking

/// A synthetic ESPN loader: answers every request with one fixed payload, can hold requests until released, and
/// counts what it saw. Never touches the network.
actor GatedScheduleLoader: HTTPDataLoading {
    private(set) var entered = 0
    private var payload: Data
    private var holding = false
    private var held: [CheckedContinuation<Void, Never>] = []

    init(payload: Data) { self.payload = payload }

    func setPayload(_ data: Data) { payload = data }
    func hold() { holding = true }
    func stopHolding() { holding = false }

    func releaseHeld() {
        let waiting = held
        held = []
        for continuation in waiting { continuation.resume() }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        entered += 1
        let answer = payload  // Captured at entry: a held request answers with what it asked for.
        if holding { await withCheckedContinuation { held.append($0) } }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (answer, response)
    }

    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) { throw URLError(.unsupportedURL) }
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }
}
