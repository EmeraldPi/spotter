import SwiftUI

/// Marks the first row of a pushed Settings screen: focus on it scrolls the column fully to the top (see
/// `TVTabBarFadeController.scrollToTop`), so Up can reach the tab bar again.
struct TVSettingsTopRow: ViewModifier {
    let tabBarFade: TVTabBarFadeController?
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .onChange(of: isFocused) { _, focused in
                if focused { tabBarFade?.scrollToTop() }
            }
    }
}
