import Foundation
import SpotterModels
import Testing

@testable import Storage

@Suite struct CredentialBindingTests {
    let id = SourceID.new()

    @Test func aSourceNobodyTracksMayRequest() {
        #expect(CredentialBinding().mayRequest(sourceID: id))
    }

    @Test func matchingRevisionsMayRequest() {
        var b = CredentialBinding()
        b.setConfig("r1", for: id)
        b.setCredential("r1", for: id)
        #expect(b.mayRequest(sourceID: id))
    }

    @Test func metadataAheadOfTheSecretBlocks() {
        var b = CredentialBinding()
        b.setConfig("r1", for: id)
        b.setCredential("r1", for: id)
        b.setConfig("r2", for: id)  // a connection edit arrived, its credential has not
        #expect(!b.mayRequest(sourceID: id))
        b.setConfig("r2", for: id)
        b.setCredential("r2", for: id)
        #expect(b.mayRequest(sourceID: id))
    }

    @Test func metadataWithNoCredentialYetBlocks() {
        var b = CredentialBinding()
        b.setConfig("r1", for: id)
        #expect(!b.mayRequest(sourceID: id))
    }

    @Test func aSecretAheadOfTheMetadataBlocks() {
        var b = CredentialBinding()
        b.setConfig("r1", for: id)
        b.setCredential("r2", for: id)
        #expect(!b.mayRequest(sourceID: id))
        var lone = CredentialBinding()
        lone.setCredential("r2", for: id)
        #expect(!lone.mayRequest(sourceID: id))
    }

    @Test func removingASourceForgetsBothSides() {
        var b = CredentialBinding()
        b.setConfig("r1", for: id)
        b.setCredential("r2", for: id)
        b.remove(id)
        #expect(b.mayRequest(sourceID: id))
        #expect(b.config.isEmpty && b.credential.isEmpty)
    }

    @Test func otherSourcesAreIndependent() {
        var b = CredentialBinding()
        let other = SourceID.new()
        b.setConfig("r1", for: id)
        #expect(!b.mayRequest(sourceID: id))
        #expect(b.mayRequest(sourceID: other))
    }

    @Test func roundTripsThroughCodable() throws {
        var b = CredentialBinding()
        b.setConfig("r1", for: id)
        b.setCredential("r0", for: id)
        let decoded = try JSONDecoder().decode(CredentialBinding.self, from: JSONEncoder().encode(b))
        #expect(decoded == b)
        #expect(!decoded.mayRequest(sourceID: id))
    }
}

/// Fix round 4 (b): the local fencing generation.
@Suite struct CredentialBindingGenerationTests {
    let id = SourceID.new()

    @Test func aSetConfigWithUnchangedStampsStillBlocksUntilTheCredentialIsCommittedAgain() {
        var b = CredentialBinding()
        b.setConfig("r1", for: id)
        b.setCredential("r1", for: id)
        #expect(b.mayRequest(sourceID: id))
        b.setConfig("r1", for: id)  // path-only or email-username edit: same revision, new generation
        #expect(!b.mayRequest(sourceID: id))
        b.setCredential("r1", for: id)
        #expect(b.mayRequest(sourceID: id))
    }

    @Test func generationsAreNeverReusedAfterForgettingASource() {
        var b = CredentialBinding()
        b.setConfig("r1", for: id)
        b.setCredential("r1", for: id)
        let issued = b.configGeneration[id]
        b.setConfig(nil, for: id)
        b.setConfig("r1", for: id)
        #expect(b.configGeneration[id] != issued)
        #expect(!b.mayRequest(sourceID: id))
    }

    @Test func dataWrittenBeforeGenerationsDecodesAndKeepsIssuingFreshOnes() throws {
        let legacy = #"{"config":[],"credential":[]}"#
        var b = try JSONDecoder().decode(CredentialBinding.self, from: Data(legacy.utf8))
        #expect(b.mayRequest(sourceID: id))
        b.setConfig("r1", for: id)
        b.setCredential("r1", for: id)
        let decoded = try JSONDecoder().decode(CredentialBinding.self, from: JSONEncoder().encode(b))
        #expect(decoded == b && decoded.mayRequest(sourceID: id))
        var next = decoded
        next.setConfig("r1", for: id)
        #expect(next.configGeneration[id]! > b.configGeneration[id]!)
    }

    @Test func neverBoundMeansAConnectionIsKnownButNoCredentialWasEverBoundOrInvalidated() {
        var b = CredentialBinding()
        #expect(!b.isNeverBound(id))  // nobody tracks it
        b.setConfig("r1", for: id)
        #expect(b.isNeverBound(id))  // the first pair arrived, no credential was ever bound
        b.setCredential("r1", for: id)
        #expect(!b.isNeverBound(id))  // bound
        b.setConfig("r2", for: id)
        #expect(!b.isNeverBound(id))  // a later connection change is NOT this state: it must stay blocked
        #expect(!b.mayRequest(sourceID: id))
        var invalidated = CredentialBinding()
        invalidated.setConfig("r1", for: id)
        invalidated.invalidate(id)
        #expect(!invalidated.isNeverBound(id))  // an explicit invalidation is never healed by the bookkeeping
        invalidated.remove(id)
        #expect(!invalidated.isNeverBound(id))
    }
}
