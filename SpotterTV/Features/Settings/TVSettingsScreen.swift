import SwiftUI

/// The fixed frame of the tvOS Settings tab, like the system Settings app: a large decorative symbol on the left that never
/// moves, and a right column (the navigation stack) that is the only part replaced by a push. It paints no background, so the
/// tab shows the same system backdrop as the others. The root shows no visible title (VoiceOver heading only); a pushed
/// screen's title appears under the symbol. Positions are fractions of the 16:9 screen.
struct TVSettingsScreen<Column: View>: View {
    let symbol: String
    /// Title of the pushed screen, or nil at the root.
    let detailTitle: String?
    @ViewBuilder let column: () -> Column
    @State private var width: CGFloat = 1920
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        // The height comes from the width: the measured height excludes the tab bar and bottom insets even with
        // `ignoresSafeArea`, which shrank the composition.
        let height = width * 9 / 16
        let side = width * 0.2835
        let bleed = width * 0.02
        let palette = TVSettingsPalette(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        ZStack(alignment: .topLeading) {
            VStack(spacing: height * 0.035) {
                RoundedRectangle(cornerRadius: side * 0.235, style: .continuous)
                    .fill(palette.square)
                    .overlay {
                        Image(systemName: symbol)
                            .font(.system(size: side * 0.31, weight: .medium))
                            .foregroundStyle(palette.symbol)
                            .contentTransition(.opacity)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: symbol)
                    }
                    .frame(width: side, height: side)
                    .accessibilityHidden(true)
                if let detailTitle {
                    Text(detailTitle)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(palette.title)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    // VoiceOver heading only: nothing draws.
                    Text("Settings")
                        .accessibilityAddTraits(.isHeader)
                        .frame(width: 1, height: 1)
                        .opacity(0)
                        .accessibilityHidden(false)
                }
            }
            .frame(width: width * 0.33)
            .padding(.leading, width * 0.09)
            .padding(.top, height * 0.18)

            // Ends inside the trailing and bottom safe areas, bleed included, so the nested stack gets no extra side inset.
            column()
                .frame(width: width * 0.448 + bleed * 2, height: height * 0.77)
                .padding(.leading, width * 0.49 - bleed)
                .padding(.top, height * 0.115)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { measured in
            if measured > 0, measured != width { width = measured }
        }
        .environment(\.tvSettingsRowHeight, width * 0.0344)
        .environment(\.tvSettingsBleed, bleed)
    }
}

extension EnvironmentValues {
    /// The minimum height of one Settings capsule row (3.44 % of the screen width).
    @Entry var tvSettingsRowHeight: CGFloat = 66
    /// Room kept on each side of the Settings column for a focused row's lift and shadow.
    @Entry var tvSettingsBleed: CGFloat = 38
}
