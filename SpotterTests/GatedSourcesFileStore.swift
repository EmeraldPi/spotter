import Foundation
import Storage

/// An in-memory `sources.json` whose next save (once armed) suspends until released, then throws.
actor GatedSourcesFileStore: SourcesFileStoring {
    struct Failure: Error {}

    private var data: Data?
    private var armed = false
    private(set) var savesInFlight = 0
    private var waiter: CheckedContinuation<Void, Never>?

    func arm() { armed = true }

    func loadData() async throws -> Data? { data }

    func saveData(_ data: Data) async throws {
        if armed {
            armed = false
            savesInFlight += 1
            await withCheckedContinuation { waiter = $0 }
            savesInFlight -= 1
            throw Failure()
        }
        self.data = data
    }

    func release() {
        waiter?.resume()
        waiter = nil
    }
}
