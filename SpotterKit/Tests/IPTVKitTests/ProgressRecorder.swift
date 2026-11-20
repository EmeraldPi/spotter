import Foundation
import Synchronization
@testable import IPTVKit

/// Collects progress updates from a `@Sendable` callback.
final class ProgressRecorder: Sendable {
    private let storage = Mutex<[LoadProgress]>([])
    var updates: [LoadProgress] { storage.withLock { $0 } }
    var callback: @Sendable (LoadProgress) -> Void { { [self] update in storage.withLock { $0.append(update) } } }
}
