import SwiftUI

/// A 44-point glass circle button with an explicit VoiceOver label and optional state value.
struct PlayerControlButton: View {
    let title: String
    let systemImage: String
    var value: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
    }
}
