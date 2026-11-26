import SpotterModels
import SwiftUI

/// The appearance choice as click-to-select buttons. The shared phone `Picker` renders as a segmented chooser on tvOS 27.2 whose
/// selection follows FOCUS, so moving across the row would flip the whole app's color scheme; here only a click selects.
struct TVAppearanceSection: View {
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        Section("Appearance") {
            TVChoiceButtons(
                title: "Appearance", options: [AppearancePreference.system, .light, .dark],
                label: Self.title,
                selection: Binding(
                    get: { preferencesStore.preferences.appearance },
                    set: { preferencesStore.setAppearance($0) }))
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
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
