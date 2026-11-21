import SpotterModels
import SwiftUI
import Testing
@testable import Spotter

struct AppearancePreferenceTests {
    @Test func systemDoesNotForceColorScheme() {
        #expect(AppearancePreference.system.colorScheme == nil)
    }

    @Test func darkAndLightMapExplicitly() {
        #expect(AppearancePreference.dark.colorScheme == .dark)
        #expect(AppearancePreference.light.colorScheme == .light)
    }
}
