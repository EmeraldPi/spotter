import SwiftUI

/// The scrolling rows of the Settings root and of every detail. The scroll view
/// clips to its frame (rows must not slide under the tab bar), so the rows are inset by the bleed: a focused row's lift and
/// shadow then stay inside the clip and its rounded ends are never cut.
struct TVSettingsColumn<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.tvSettingsRowHeight) private var height
    @Environment(\.tvSettingsBleed) private var bleed

    var body: some View {
        ScrollView {
            VStack(spacing: height * 0.22) { content() }
                // Without rows the column would shrink to its padding and squeeze the empty message laid over it.
                .frame(maxWidth: .infinity)
                .padding(.vertical, height * 0.3)
                .padding(.horizontal, bleed)
        }
        .scrollIndicators(.hidden)
    }
}
