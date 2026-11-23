import Foundation
import SpotterNetworking

/// Loader for the evidence renders: every request fails offline, so no render ever touches the network.
struct EvidenceOfflineLoader: HTTPDataLoading {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        throw URLError(.notConnectedToInternet)
    }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.notConnectedToInternet)
    }
}
