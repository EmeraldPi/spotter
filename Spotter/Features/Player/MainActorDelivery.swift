import Foundation

/// Runs UI-callback work on the main actor, synchronously when the caller is already on the main thread.
///
/// AVKit calls its Picture in Picture delegate and KVO on the main thread. Hopping through a `Task` would defer
/// the work to a later turn, so `willStart` could reach the coordinator AFTER the app's background `applyContext`
/// and an automatic inline start would be suspended as ineligible. Running inline keeps the callback order AVKit
/// produced. Off the main thread (never expected from AVKit) it falls back to a main-actor task.
enum MainActorDelivery {
    static func run(_ work: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { work() }
        } else {
            Task { @MainActor in work() }
        }
    }
}
