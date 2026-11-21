import SpotterModels
import SwiftUI

struct AppearanceSettingsSection: View {
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        Section("Appearance") {
            Picker("Appearance", selection: Binding(
                get: { preferencesStore.preferences.appearance },
                set: { preferencesStore.setAppearance($0) }
            )) {
                ForEach(AppearancePreference.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
        }
    }
}

#if DEBUG
#Preview("Appearance – light") {
    List { AppearanceSettingsSection() }
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
        .preferredColorScheme(.light)
}

#Preview("Appearance – dark") {
    List { AppearanceSettingsSection() }
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
        .preferredColorScheme(.dark)
}
#endif
