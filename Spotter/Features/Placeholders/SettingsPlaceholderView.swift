import SwiftUI

struct SettingsPlaceholderView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Settings arrive later", systemImage: "gearshape")
                .navigationTitle("Settings")
        }
    }
}
