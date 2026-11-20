/// Limits how often progress is reported. Pure: the owner passes `now`.
public struct ProgressThrottle: Sendable {
    private let minimumInterval: Duration
    private var last: ContinuousClock.Instant?

    public init(minimumInterval: Duration = .milliseconds(100)) {
        self.minimumInterval = minimumInterval
    }

    public mutating func shouldEmit(at now: ContinuousClock.Instant, force: Bool = false) -> Bool {
        if !force, let last, now - last < minimumInterval { return false }
        last = now
        return true
    }
}
