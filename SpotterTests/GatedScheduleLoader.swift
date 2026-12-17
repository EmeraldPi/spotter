import Foundation
import SpotterNetworking

/// A synthetic ESPN loader: answers every request with one fixed payload (or per-route scripted
/// steps), can hold requests until released, and counts/records what it saw. Never touches the
/// network. Routes are matched by URL substring, longest match wins (ties: earliest registered);
/// each matching request consumes
/// the route's next step at entry (the last step repeats), so a held request keeps the answer it
/// asked for. `waitForStarted`/`waitForCompleted` are explicit condition signals — callers suspend
/// until the recorded count is reached, with no sleeps or yield loops; the waking event must be
/// one the test itself triggers or releases. The waits are cancellation-aware: cancelling the
/// waiting task removes its waiter and throws `CancellationError` promptly instead of hanging
/// (the baseline suite also carries a `.timeLimit` backstop). Held requests are not cancelled
/// implicitly; tests release them with `releaseHeld()` (deferred cleanup in the baseline suite).
actor GatedScheduleLoader: HTTPDataLoading {
    enum Step: Sendable {
        case ok(Data, status: Int = 200)
    }

    private struct Route {
        let substring: String
        var steps: [Step]
        var cursor = 0
    }

    private(set) var entered = 0
    private(set) var startedURLs: [String] = []
    private(set) var completedURLs: [String] = []
    /// Sum of the bodies returned so far (decoded-body bytes at this seam, not wire bytes).
    private(set) var responseBytes = 0
    private var payload: Data
    private var routes: [Route] = []
    private var holding = false
    private var holdMatching: String?
    /// Additional held substrings (#13): multiple routes can be held independently and released
    /// per-substring via `releaseHeld(matching:)`, so a test can complete one leg while another
    /// remains held. Empty by default; existing single-hold callers are unaffected.
    private var additionalHolds: Set<String> = []
    private struct HeldRequest {
        let address: String
        let continuation: CheckedContinuation<Void, Never>
    }
    private var held: [HeldRequest] = []
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

    init(payload: Data) { self.payload = payload }

    func setPayload(_ data: Data) { payload = data }

    /// Registers (or replaces, keeping its position) the scripted steps for one URL substring.
    func setRoute(matching substring: String, steps: [Step]) {
        if let index = routes.firstIndex(where: { $0.substring == substring }) {
            routes[index] = Route(substring: substring, steps: steps)
        } else {
            routes.append(Route(substring: substring, steps: steps))
        }
    }

    func hold() {
        holding = true
        holdMatching = nil
    }

    /// Holds only requests whose address contains `substring`; all others answer immediately.
    func hold(matching substring: String) {
        holding = true
        holdMatching = substring
    }

    /// Adds another independently held substring (#13; see `additionalHolds`).
    func holdAdditional(matching substring: String) {
        holding = true
        additionalHolds.insert(substring)
    }

    func stopHolding() {
        holding = false
        holdMatching = nil
        additionalHolds = []
    }

    /// Releases held requests, optionally only those whose address contains `substring` (#13).
    /// With no argument every held request is released (the original behavior).
    func releaseHeld(matching substring: String? = nil) {
        var waiting: [HeldRequest] = []
        held = held.filter { request in
            if let substring, !request.address.contains(substring) { return true }
            waiting.append(request)
            return false
        }
        for request in waiting { request.continuation.resume() }
    }

    func startedCount(matching substring: String) -> Int {
        startedURLs.filter { $0.contains(substring) }.count
    }

    func completedCount(matching substring: String) -> Int {
        completedURLs.filter { $0.contains(substring) }.count
    }

    /// Suspends until at least `count` started requests contain `substring`.
    /// Throws `CancellationError` if the waiting task is cancelled (waiter removed first).
    func waitForStarted(matching substring: String, count: Int) async throws {
        while startedCount(matching: substring) < count {
            try Task.checkCancellation()
            let id = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { waiters[id] = $0 }
            } onCancel: {
                Task { await self.cancelWaiter(id) }
            }
        }
    }

    /// Suspends until at least `count` requests have completed (returned) containing `substring`.
    /// Throws `CancellationError` if the waiting task is cancelled (waiter removed first).
    func waitForCompleted(matching substring: String, count: Int) async throws {
        while completedCount(matching: substring) < count {
            try Task.checkCancellation()
            let id = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { waiters[id] = $0 }
            } onCancel: {
                Task { await self.cancelWaiter(id) }
            }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume()
    }

    private func wakeWaiters() {
        let waiting = Array(waiters.values)
        waiters = [:]
        for continuation in waiting { continuation.resume() }
    }

    private func answer(for address: String) -> Step {
        let candidates = routes.indices.filter { address.contains(routes[$0].substring) && !routes[$0].steps.isEmpty }
        guard let index = candidates.max(by: { routes[$0].substring.count < routes[$1].substring.count })
        else { return .ok(payload) }
        let step = routes[index].steps[min(routes[index].cursor, routes[index].steps.count - 1)]
        routes[index].cursor += 1
        return step
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        entered += 1
        let address = request.url!.absoluteString
        startedURLs.append(address)
        wakeWaiters()
        let answer = answer(for: address)  // Captured at entry: a held request answers with what it asked for.
        let isHeld = holding && (holdMatching.map({ address.contains($0) }) ?? true
            || additionalHolds.contains { address.contains($0) })
        if isHeld {
            await withCheckedContinuation { held.append(HeldRequest(address: address, continuation: $0)) }
        }
        let (status, body): (Int, Data) =
            switch answer {
            case .ok(let data, let status): (status, data)
            }
        completedURLs.append(address)
        responseBytes += body.count
        wakeWaiters()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (body, response)
    }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }
}
