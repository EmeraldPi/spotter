import Foundation
import SpotterModels
import Storage

/// A recording `SourceCredentialGating` for hosted tests. `commitValidated` writes through the given secret store
/// (as the real fenced path does) unless told not to.
actor FakeCredentialGate: SourceCredentialGating {
    struct Edit: Equatable {
        var id: SourceID
        var stampInvisible: Bool
    }

    private let store: (any SecretStore)?
    private(set) var requestAsks: [SourceID] = []
    private(set) var edits: [Edit] = []
    private(set) var commits: [SourceID] = []
    private(set) var removals: [(id: SourceID, byLocalUser: Bool)] = []
    private var denied: Set<SourceID> = []
    private var deniesAll = false
    private var commitResult = true
    private var events: [String] = []

    init(writingTo store: (any SecretStore)?) { self.store = store }

    func deny(_ id: SourceID) { denied.insert(id) }
    func allow(_ id: SourceID) { denied.remove(id) }
    func denyEverything(_ value: Bool) { deniesAll = value }
    func setCommitResult(_ value: Bool) { commitResult = value }
    var log: [String] { events }

    func mayRequest(sourceID: SourceID) async -> Bool {
        requestAsks.append(sourceID)
        return !deniesAll && !denied.contains(sourceID)
    }

    func connectionEdited(_ source: Source, stampInvisible: Bool) async {
        edits.append(Edit(id: source.id, stampInvisible: stampInvisible))
        events.append("edit")
    }

    func commitValidated(secrets: SourceSecrets, for source: Source) async throws -> Bool {
        events.append("commit")
        guard commitResult else { return false }
        try await store?.setSourceSecrets(secrets, for: source.id)
        commits.append(source.id)
        return true
    }

    func sourceRemoved(_ source: Source, byLocalUser: Bool) async {
        removals.append((source.id, byLocalUser))
        events.append("removed")
    }
}
