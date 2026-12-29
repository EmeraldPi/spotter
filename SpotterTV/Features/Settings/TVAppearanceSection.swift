import SpotterModels
import SwiftUI

/// The Appearance screen's rows: System, Light and Dark, one capsule each, with a checkmark on the stored choice. The shared
/// phone `Picker` renders as a segmented chooser on tvOS 27.2 whose selection follows FOCUS, so moving across it would flip
/// the whole app's color scheme; here only a click selects. Selection is not tint alone (Differentiate Without Color): the
/// checkmark is a drawn shape and the selected trait carries the state, so each button's name is exactly its option title.
struct TVAppearanceSection: View {
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let selection = preferencesStore.preferences.appearance
        ForEach([AppearancePreference.system, .light, .dark], id: \.self) { option in
            let isSelected = option == selection
            Button {
                if !isSelected { preferencesStore.setAppearance(option) }
            } label: {
                TVSettingsRowLabel(title: Self.title(for: option), mark: isSelected ? .checkmark : .none)
            }
            .buttonStyle(TVSettingsRowStyle())
            .accessibilityLabel(Self.title(for: option))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    static func title(for option: AppearancePreference) -> String {
        switch option {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}
