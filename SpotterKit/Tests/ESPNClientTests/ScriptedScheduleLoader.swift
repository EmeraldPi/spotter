import Foundation
import SpotterNetworking

/// URL-substring → scripted sequence of replies/errors. Each match consumes the next step of its
/// rule's sequence; the last step repeats once the sequence is exhausted. Records every request.
actor ScriptedScheduleLoader: HTTPDataLoading {
    enum Step: Sendable {
        case ok(Data, status: Int = 200, headers: [String: String] = [:])
        case fail(any Error)
    }

    private struct Rule {
        let substring: String
        let steps: [Step]
        var cursor = 0
    }

    private var rules: [Rule]
    private(set) var requests: [URLRequest] = []
    private var attemptsBySubstring: [String: Int] = [:]
    private var holdSubstring: String?
    private var held: [CheckedContinuation<Void, Never>] = []

    /// Holds matching requests (after their scripted step is consumed) until `releaseHeld()`.
    func hold(matching substring: String) { holdSubstring = substring }
    func releaseHeld() {
        holdSubstring = nil
        let waiting = held
        held = []
        for continuation in waiting { continuation.resume() }
    }

    init(_ rules: [(String, [Step])]) {
        self.rules = rules.map { Rule(substring: $0.0, steps: $0.1) }
    }

    /// Total number of `data(for:)` calls.
    var totalAttempts: Int { requests.count }

    /// Number of requests whose URL matched the given rule substring.
    func attempts(matching substring: String) -> Int { attemptsBySubstring[substring, default: 0] }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        requests.append(request)
        guard let index = rules.firstIndex(where: { url.absoluteString.contains($0.substring) }),
              !rules[index].steps.isEmpty
        else { throw URLError(.badURL) }
        attemptsBySubstring[rules[index].substring, default: 0] += 1
        if let holdSubstring, url.absoluteString.contains(holdSubstring) {
            await withCheckedContinuation { held.append($0) }
        }
        let steps = rules[index].steps
        let step = steps[min(rules[index].cursor, steps.count - 1)]
        rules[index].cursor += 1
        switch step {
        case .fail(let error):
            throw error
        case .ok(let data, let status, let headers):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
            return (data, response)
        }
    }
}
