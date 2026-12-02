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
