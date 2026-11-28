import Testing
@testable import Spotter

@Suite struct PlayerPiPButtonStateTests {
    @Test func unavailableIsDisabled() {
        let state = PlayerPiPButtonState.make(isPossible: false, isActive: false)
        #expect(!state.isEnabled)
        #expect(state.title == "Picture in Picture")
        #expect(state.value == "Unavailable")
    }

    @Test func inactiveOffersEnter() {
        let state = PlayerPiPButtonState.make(isPossible: true, isActive: false)
        #expect(state.isEnabled)
        #expect(state.value == "Enter")
        #expect(state.identifier == "pip.enter")
        #expect(state.title == "Picture in Picture")
    }

    @Test func activeOffersExitEvenWhenNotPossible() {
        let state = PlayerPiPButtonState.make(isPossible: false, isActive: true)
        #expect(state.isEnabled)
        #expect(state.value == "Exit")
        #expect(state.identifier == "pip.exit")
        #expect(state.title == "Picture in Picture")
    }
}
