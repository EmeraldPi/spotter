#if DEBUG
import Foundation
import SpotterNetworking

/// Demo/preview loader: every request fails locally, so a preview store can never reach ESPN.
struct OfflineScheduleLoader: HTTPDataLoading {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.notConnectedToInternet)
    }
}
#endif
