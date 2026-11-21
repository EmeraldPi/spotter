import Foundation
import SpotterModels
import Testing
@testable import Spotter

@Suite struct SearchTriggerTests {
    private static let sourceA = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!)
    private static let sourceB = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!)
    private static let request = UUID()

    private static func trigger(
        query: String = "lakers", requestID: UUID = request, gamesRevision: Int = 1, contentRevision: Int = 1,
        enabled: Set<SourceID> = [sourceA, sourceB], isReady: Bool = true, isSelected: Bool = true,
        isRoot: Bool = true, isForeground: Bool = true
    ) -> SearchTrigger {
        SearchTrigger(
            query: query, requestID: requestID, gamesRevision: gamesRevision, contentRevision: contentRevision,
            enabledSourceIDs: enabled, isReady: isReady, isSelected: isSelected, isRoot: isRoot,
            isForeground: isForeground)
    }

    @Test func identicalInputsAreEqual() {
        #expect(Self.trigger() == Self.trigger())
    }

    @Test func everyFieldInvalidatesEquality() {
        let base = Self.trigger()
        #expect(base != Self.trigger(query: "celtics"))
        #expect(base != Self.trigger(requestID: UUID()))
        #expect(base != Self.trigger(gamesRevision: 2))
        #expect(base != Self.trigger(contentRevision: 2))
        #expect(base != Self.trigger(isReady: false))
        #expect(base != Self.trigger(enabled: [Self.sourceA]))
        #expect(base != Self.trigger(isSelected: false))
        #expect(base != Self.trigger(isRoot: false))
        #expect(base != Self.trigger(isForeground: false))
    }

    @Test func enabledIDsInvalidateBeforeContentRevisionChanges() {
        let before = Self.trigger(contentRevision: 5, enabled: [Self.sourceA, Self.sourceB])
        let after = Self.trigger(contentRevision: 5, enabled: [Self.sourceA])
        #expect(before != after)
    }

    @Test func searchesOnlyWhenSelectedRootAndForeground() {
        #expect(Self.trigger().shouldSearch)
        #expect(!Self.trigger(isSelected: false).shouldSearch)  // hidden tab
        #expect(!Self.trigger(isRoot: false).shouldSearch)  // pushed game detail
        #expect(!Self.trigger(isForeground: false).shouldSearch)  // background
    }
}
