import Foundation
import SpotterModels

/// A snapshot of a channel-list load, reported while it runs.
public struct LoadProgress: Sendable, Hashable {
    public enum Phase: Sendable, Hashable { case connecting, downloading, saving }

    public var phase: Phase
    public var kind: SourceKind
    /// Exact count received so far (M3U: after VOD/section filtering; Xtream: JSON objects).
    public var channels: Int
    public var bytesReceived: Int64
    /// Content-Length when it is > 0 and the response is not compressed, otherwise nil.
    public var bytesExpected: Int64?
    /// Set once at `.connecting` and carried through every later update.
    public var startedAt: ContinuousClock.Instant

    public init(phase: Phase, kind: SourceKind, channels: Int, bytesReceived: Int64, bytesExpected: Int64?, startedAt: ContinuousClock.Instant) {
        self.phase = phase
        self.kind = kind
        self.channels = channels
        self.bytesReceived = bytesReceived
        self.bytesExpected = bytesExpected
        self.startedAt = startedAt
    }

    public static func connecting(_ kind: SourceKind, startedAt: ContinuousClock.Instant) -> LoadProgress {
        LoadProgress(phase: .connecting, kind: kind, channels: 0, bytesReceived: 0, bytesExpected: nil, startedAt: startedAt)
    }

    /// URLSession decompresses transparently, so a compressed `Content-Length` is the wrong unit.
    static func expectedBytes(of response: HTTPURLResponse) -> Int64? {
        let length = response.expectedContentLength
        guard length > 0 else { return nil }
        let encoding = response.value(forHTTPHeaderField: "Content-Encoding")?.trimmingCharacters(in: .whitespaces).lowercased()
        guard encoding == nil || encoding == "" || encoding == "identity" else { return nil }
        return length
    }
}
