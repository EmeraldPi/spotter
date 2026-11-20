/// Injected time for the controller: a monotonic reading and a cancellation-aware sleep.
/// Production uses `ContinuousClock`; tests drive a manual clock and never wait on the wall clock.
public struct PlaybackTiming: Sendable {
    public var now: @MainActor @Sendable () -> Duration
    public var sleep: @Sendable (Duration) async throws -> Void

    public init(
        now: @escaping @MainActor @Sendable () -> Duration,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        self.now = now
        self.sleep = sleep
    }

    private static let origin = ContinuousClock.now

    public static let live = PlaybackTiming(
        now: { origin.duration(to: ContinuousClock.now) },
        sleep: { try await ContinuousClock().sleep(for: $0) })
}
