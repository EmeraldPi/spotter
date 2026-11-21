import Foundation
import Testing
@testable import Spotter

@MainActor
struct SearchNavigationStateTests {
    @Test func startsEmpty() {
        let state = SearchNavigationState()
        #expect(state.query.isEmpty)
        #expect(state.path.isEmpty)
    }

    @Test func openReplacesQueryAndClearsDetailPath() {
        let state = SearchNavigationState()
        state.query = "old"
        state.path = [SearchRoute(gameID: "g1"), SearchRoute(gameID: "g2")]
        let before = state.requestID
        state.open("Lakers Celtics")
        #expect(state.query == "Lakers Celtics")
        #expect(state.path.isEmpty)
        #expect(state.requestID != before)
    }

    @Test func reopenSameQueryResetsPath() {
        let state = SearchNavigationState()
        state.open("Lakers Celtics")
        let first = state.requestID
        state.path = [SearchRoute(gameID: "g1")]
        state.open("Lakers Celtics")
        #expect(state.query == "Lakers Celtics")
        #expect(state.path.isEmpty)
        #expect(state.requestID != first)
    }

    @Test func manualEditsAndPathAreNotChangedWithoutAnExplicitOpen() {
        let state = SearchNavigationState()
        state.open("Lakers")
        let request = state.requestID
        state.query = "Lakers Celtics typed by hand"
        state.path = [SearchRoute(gameID: "g9")]
        // A tab change or view recreation only re-reads the same object; nothing resets it.
        let reread = state
        #expect(reread.query == "Lakers Celtics typed by hand")
        #expect(reread.path == [SearchRoute(gameID: "g9")])
        #expect(reread.requestID == request)
    }

    @Test func routeIdentityIsTheGameID() {
        #expect(SearchRoute(gameID: "g1") == SearchRoute(gameID: "g1"))
        #expect(SearchRoute(gameID: "g1") != SearchRoute(gameID: "g2"))
        #expect(SearchRoute(gameID: "g1").gameID == "g1")
    }
}
